#!/usr/bin/env python3
"""Pure planning, manifest validation, and runtime parity checks for CI."""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import uuid
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

import yaml

type ArticleType = Literal["md", "rmd"]
type WorkflowBuildPlan = SkipPlan | BuildPlan

SLUG_PATTERN = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")


class PlanError(ValueError):
    """Domain error raised on invalid inputs, metadata, manifests, or drift."""


@dataclass(frozen=True, slots=True)
class WorkflowInputs:
    """Raw workflow dispatch inputs supplied to the planning stage."""

    article_name: str
    article_title: str = ""
    article_labels: str = ""


@dataclass(frozen=True, slots=True)
class RuntimePolicy:
    """Authoritative container image references for build and CI workflows."""

    pandoc: str
    gnur: str

    def images_by_name(self) -> dict[str, str]:
        """Return mapping of logical runtime names to container references."""
        return {"pandoc": self.pandoc, "gnur": self.gnur}


@dataclass(frozen=True, slots=True)
class SkipPlan:
    """Plan indicating no article inputs were supplied and build is skipped."""

    build: Literal[False] = False

    def to_dict(self) -> dict[str, object]:
        """Serialise skip decision to a JSON-compatible mapping."""
        return {"build": False}


@dataclass(frozen=True, slots=True)
class BuildPlan:
    """Deterministic build plan derived from inputs and article front matter."""

    slug: str
    article_type: ArticleType
    article_file: Path
    title: str
    labels: tuple[str, ...]
    runtime_image: str
    build: Literal[True] = True

    def to_dict(self) -> dict[str, object]:
        """Serialise build plan to a JSON-compatible mapping."""
        return {
            "build": True,
            "slug": self.slug,
            "type": self.article_type,
            "file": self.article_file.as_posix(),
            "title": self.title,
            "labels": list(self.labels),
            "runtime_image": self.runtime_image,
        }


@dataclass(frozen=True, slots=True)
class ArtifactManifest:
    """Immutable metadata contract bundled inside the build artefact."""

    slug: str
    article_type: ArticleType
    title: str
    labels: tuple[str, ...]
    has_images: bool

    def to_dict(self) -> dict[str, object]:
        """Serialise manifest to a JSON-compatible mapping."""
        return {
            "slug": self.slug,
            "article_type": self.article_type,
            "title": self.title,
            "labels": list(self.labels),
            "has_images": self.has_images,
        }


@dataclass(frozen=True, slots=True)
class WorkflowImageRef:
    """Container image declaration discovered in a GitHub Actions workflow."""

    workflow: Path
    job: str
    image: str


@dataclass(frozen=True, slots=True)
class VersionDrift:
    """Mismatch between a workflow container reference and RuntimePolicy."""

    message: str


def validate_slug(slug: str) -> str:
    """Validate lowercase kebab-case slug and forbid '-assets' suffix."""
    if not SLUG_PATTERN.match(slug):
        raise PlanError(f"Invalid slug '{slug}': must match {SLUG_PATTERN.pattern}")
    if slug.endswith("-assets"):
        raise PlanError(
            f"Invalid slug '{slug}': slugs ending in '-assets' are forbidden."
        )
    return slug


def parse_runtime_policy(raw_json: str) -> RuntimePolicy:
    """Parse and validate authoritative container tags from JSON text."""
    try:
        parsed = json.loads(raw_json)
    except json.JSONDecodeError as exc:
        raise PlanError(f"Invalid runtime policy JSON: {exc}") from exc

    if not isinstance(parsed, dict):
        raise PlanError("Runtime policy must be a JSON object.")

    expected_keys = {"pandoc", "gnur"}
    actual_keys = set(parsed.keys())
    if actual_keys != expected_keys:
        raise PlanError("Runtime policy keys must be exactly 'pandoc' and 'gnur'.")

    validated: dict[str, str] = {}
    for key in ("pandoc", "gnur"):
        value = parsed[key]
        if not isinstance(value, str) or not value.strip() or value != value.strip():
            raise PlanError(f"Runtime image for '{key}' must be a non-empty string.")
        if ":" not in value or value.endswith(":"):
            raise PlanError(
                f"Runtime image for '{key}' must include an explicit tag: {value}"
            )
        validated[key] = value

    return RuntimePolicy(pandoc=validated["pandoc"], gnur=validated["gnur"])


def extract_front_matter(text: str) -> dict[str, object]:
    """Extract YAML front-matter mapping from Markdown or R Markdown text."""
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return {}

    end_idx: int | None = None
    for idx, line in enumerate(lines[1:], start=1):
        if line.strip() in ("---", "..."):
            end_idx = idx
            break

    if end_idx is None:
        raise PlanError("Unterminated YAML front matter.")

    try:
        parsed = yaml.safe_load("\n".join(lines[1:end_idx]))
    except yaml.YAMLError as exc:
        raise PlanError(f"Invalid YAML front matter: {exc}") from exc

    if parsed is None:
        return {}
    if not isinstance(parsed, dict):
        raise PlanError("YAML front matter must be a mapping.")
    return {str(k): v for k, v in parsed.items()}


def _validate_single_line_title(raw_title: object, source: Path) -> str:
    if not isinstance(raw_title, str) or not raw_title.strip():
        raise PlanError(f"Resolved article title is empty for {source}")
    title = raw_title.strip()
    if "\n" in title or "\r" in title:
        raise PlanError("Article title must be a single line.")
    return title


def _parse_front_matter_tags(raw_tags: object, source: Path) -> tuple[str, ...]:
    if raw_tags is None:
        return ()
    if not isinstance(raw_tags, list):
        raise PlanError(f"Front-matter 'tags' must be a YAML list in {source}")

    clean_tags: list[str] = []
    for tag in raw_tags:
        if tag is None or not str(tag).strip():
            raise PlanError(f"Empty entry in front-matter 'tags' in {source}")
        tag_str = str(tag).strip()
        if "," in tag_str or "\n" in tag_str or "\r" in tag_str:
            raise PlanError(
                f"Front-matter tag contains invalid delimiter in {source}: {tag_str}"
            )
        clean_tags.append(tag_str)
    return tuple(clean_tags)


def _parse_override_labels(raw_labels: str) -> tuple[str, ...]:
    if "\n" in raw_labels or "\r" in raw_labels:
        raise PlanError("Resolved labels must be a single line.")
    return tuple(part.strip() for part in raw_labels.split(",") if part.strip())


def resolve_metadata(
    front_matter: dict[str, object],
    override_title: str,
    override_labels: str,
    source_path: Path,
) -> tuple[str, tuple[str, ...]]:
    """Resolve final single-line title and trimmed label tuple."""
    clean_override_title = override_title.strip()
    raw_title: object = (
        clean_override_title if clean_override_title else front_matter.get("title", "")
    )
    resolved_title = _validate_single_line_title(raw_title, source_path)

    fm_tags = _parse_front_matter_tags(front_matter.get("tags"), source_path)
    clean_override_labels = override_labels.strip()
    resolved_labels = (
        _parse_override_labels(clean_override_labels)
        if clean_override_labels
        else fm_tags
    )
    return resolved_title, resolved_labels


def detect_article_type(repo_root: Path, slug: str) -> tuple[ArticleType, Path]:
    """Detect md or rmd manuscript in an article folder, failing on dual files."""
    validate_slug(slug)
    article_dir = repo_root / slug
    if not article_dir.is_dir():
        raise PlanError(f"Article folder not found: {slug}")

    md_file = article_dir / "article.md"
    rmd_file = article_dir / "article.Rmd"
    has_md = md_file.is_file()
    has_rmd = rmd_file.is_file()

    if has_md and has_rmd:
        raise PlanError(f"Article '{slug}' contains both article.md and article.Rmd.")
    if has_md:
        return "md", Path(slug) / "article.md"
    if has_rmd:
        return "rmd", Path(slug) / "article.Rmd"
    raise PlanError(f"No article.md or article.Rmd found for '{slug}'.")


def runtime_for_type(article_type: ArticleType, policy: RuntimePolicy) -> str:
    """Select authoritative container image for an ArticleType."""
    match article_type:
        case "md":
            return policy.pandoc
        case "rmd":
            return policy.gnur
        case _:
            assert_never(article_type)


def build_workflow_plan(
    inputs: WorkflowInputs,
    repo_root: Path,
    policy: RuntimePolicy,
) -> WorkflowBuildPlan:
    """Compute SkipPlan or validated BuildPlan from dispatch inputs."""
    slug = inputs.article_name.strip()
    title_override = inputs.article_title.strip()
    labels_override = inputs.article_labels.strip()

    if not slug and not title_override and not labels_override:
        return SkipPlan()
    if not slug:
        raise PlanError("article_name is required when overrides are set.")

    article_type, rel_file = detect_article_type(repo_root, slug)
    source_path = repo_root / rel_file
    front_matter = extract_front_matter(source_path.read_text(encoding="utf-8"))
    title, labels = resolve_metadata(
        front_matter, title_override, labels_override, rel_file
    )
    runtime_image = runtime_for_type(article_type, policy)

    return BuildPlan(
        slug=slug,
        article_type=article_type,
        article_file=rel_file,
        title=title,
        labels=labels,
        runtime_image=runtime_image,
    )


def _list_regular_images(images_dir: Path) -> list[Path]:
    if not images_dir.exists():
        return []
    if not images_dir.is_dir():
        raise PlanError(f"Expected images directory, found file: {images_dir}")
    entries = sorted(images_dir.iterdir())
    non_regular = [entry for entry in entries if not entry.is_file()]
    if non_regular:
        raise PlanError(
            f"Unexpected non-regular entry in images directory: {non_regular[0]}"
        )
    return entries


def create_artifact_manifest(
    slug: str,
    article_type: ArticleType,
    title: str,
    labels: tuple[str, ...],
    public_dir: Path,
) -> ArtifactManifest:
    """Create a validated ArtifactManifest from a built article public folder."""
    validate_slug(slug)
    clean_title = _validate_single_line_title(title, public_dir)
    clean_labels = tuple(_parse_override_labels(",".join(labels)) if labels else ())

    html_file = public_dir / "article.html"
    if not html_file.is_file() or not html_file.read_text(encoding="utf-8").strip():
        raise PlanError(f"Built HTML artefact missing or empty: {html_file}")

    images = _list_regular_images(public_dir / "images")
    if article_type == "md" and images:
        raise PlanError("Markdown build artefact must not contain staged images.")

    return ArtifactManifest(
        slug=slug,
        article_type=article_type,
        title=clean_title,
        labels=clean_labels,
        has_images=bool(images),
    )


def verify_artifact_bundle(
    artifact_dir: Path,
    expected_slug: str,
) -> ArtifactManifest:
    """Validate manifest.json, article.html, and images/ inside an artefact."""
    validate_slug(expected_slug)
    manifest_path = artifact_dir / "manifest.json"
    if not manifest_path.is_file():
        raise PlanError(f"Missing artefact manifest: {manifest_path}")

    try:
        raw = json.loads(manifest_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise PlanError(f"Malformed manifest.json: {exc}") from exc

    if not isinstance(raw, dict):
        raise PlanError("manifest.json must contain a JSON object.")

    required_keys = {"slug", "article_type", "title", "labels", "has_images"}
    if set(raw.keys()) != required_keys:
        raise PlanError(
            "manifest.json keys must match slug, article_type, title, labels, "
            "has_images."
        )

    slug = raw["slug"]
    if not isinstance(slug, str) or slug != expected_slug:
        raise PlanError(
            f"Manifest slug '{slug}' does not match expected '{expected_slug}'."
        )

    article_type = raw["article_type"]
    if article_type not in ("md", "rmd"):
        raise PlanError(f"Unsupported manifest article_type: {article_type}")

    title = _validate_single_line_title(raw["title"], manifest_path)

    raw_labels = raw["labels"]
    if not isinstance(raw_labels, list):
        raise PlanError("Manifest 'labels' must be a JSON array.")
    clean_labels: list[str] = []
    for item in raw_labels:
        if not isinstance(item, str) or not item.strip() or item != item.strip():
            raise PlanError("Manifest 'labels' entries must be trimmed strings.")
        if "," in item or "\n" in item or "\r" in item:
            raise PlanError(f"Invalid delimiter in manifest label: {item}")
        clean_labels.append(item)

    has_images = raw["has_images"]
    if not isinstance(has_images, bool):
        raise PlanError("Manifest 'has_images' must be a boolean.")

    html_path = artifact_dir / "article.html"
    if not html_path.is_file() or not html_path.read_text(encoding="utf-8").strip():
        raise PlanError(f"Artefact HTML missing or empty: {html_path}")

    images_dir = artifact_dir / "images"
    images = _list_regular_images(images_dir)
    if article_type == "md" and (has_images or images_dir.exists()):
        raise PlanError("Markdown artefact bundle must not declare or carry images.")
    if has_images and not images:
        raise PlanError("Manifest declares has_images=true but images/ has no files.")
    if not has_images and images:
        raise PlanError("Manifest declares has_images=false but images/ has files.")

    return ArtifactManifest(
        slug=slug,
        article_type=article_type,
        title=title,
        labels=tuple(clean_labels),
        has_images=has_images,
    )


def extract_workflow_images(
    workflow_paths: Sequence[Path],
) -> list[WorkflowImageRef]:
    """Extract docker:// step images and job container images from workflows."""
    refs: list[WorkflowImageRef] = []
    for wf_path in workflow_paths:
        try:
            doc = yaml.safe_load(wf_path.read_text(encoding="utf-8"))
        except yaml.YAMLError as exc:
            raise PlanError(f"Invalid workflow YAML in {wf_path}: {exc}") from exc

        if not isinstance(doc, dict):
            continue
        jobs = doc.get("jobs")
        if not isinstance(jobs, dict):
            continue

        for job_name, job_cfg in jobs.items():
            if not isinstance(job_cfg, dict):
                continue
            container = job_cfg.get("container")
            if isinstance(container, str) and container.strip():
                refs.append(WorkflowImageRef(wf_path, str(job_name), container.strip()))
            elif isinstance(container, dict):
                image = container.get("image")
                if isinstance(image, str) and image.strip():
                    refs.append(WorkflowImageRef(wf_path, str(job_name), image.strip()))

            steps = job_cfg.get("steps")
            if not isinstance(steps, list):
                continue
            for step in steps:
                if not isinstance(step, dict):
                    continue
                uses = step.get("uses")
                if isinstance(uses, str) and uses.startswith("docker://"):
                    refs.append(
                        WorkflowImageRef(
                            wf_path,
                            str(job_name),
                            uses.removeprefix("docker://").strip(),
                        )
                    )
    return refs


def check_workflow_versions(
    policy: RuntimePolicy,
    workflow_paths: Sequence[Path],
) -> list[VersionDrift]:
    """Compare discovered workflow container images against RuntimePolicy."""
    allowed_by_name = policy.images_by_name()
    allowed_images = set(allowed_by_name.values())
    allowed_repos = {img.rsplit(":", 1)[0]: img for img in allowed_images}
    seen_images: set[str] = set()
    drifts: list[VersionDrift] = []

    for ref in extract_workflow_images(workflow_paths):
        seen_images.add(ref.image)
        if ref.image in allowed_images:
            continue
        repo_prefix = ref.image.rsplit(":", 1)[0] if ":" in ref.image else ref.image
        if repo_prefix in allowed_repos:
            drifts.append(
                VersionDrift(
                    f"{ref.workflow} (job '{ref.job}'): drifted image '{ref.image}' "
                    f"(expected '{allowed_repos[repo_prefix]}')."
                )
            )
        else:
            drifts.append(
                VersionDrift(
                    f"{ref.workflow} (job '{ref.job}'): unmanaged container image "
                    f"'{ref.image}'."
                )
            )

    for name, image in allowed_by_name.items():
        if image not in seen_images:
            drifts.append(
                VersionDrift(
                    f"Runtime policy entry '{name}' ('{image}') is unused across "
                    "workflows."
                )
            )

    return drifts


def format_github_outputs(fields: dict[str, str]) -> str:
    """Format key/value pairs using unique heredoc delimiters for GITHUB_OUTPUT."""
    delim = f"EOF_{uuid.uuid4().hex}"
    return "".join(f"{key}<<{delim}\n{val}\n{delim}\n" for key, val in fields.items())


def _write_github_output(path: Path, fields: dict[str, str]) -> None:
    content = format_github_outputs(fields)
    with path.open("a", encoding="utf-8") as fh:
        fh.write(content)


def _load_policy(path: Path) -> RuntimePolicy:
    if not path.is_file():
        raise PlanError(f"Runtime policy file not found: {path}")
    return parse_runtime_policy(path.read_text(encoding="utf-8"))


def _cmd_plan(args: argparse.Namespace) -> int:
    policy = _load_policy(Path(args.runtimes))
    plan = build_workflow_plan(
        WorkflowInputs(
            article_name=args.article_name,
            article_title=args.article_title,
            article_labels=args.article_labels,
        ),
        Path(args.repo_root),
        policy,
    )
    if args.github_output:
        match plan:
            case SkipPlan():
                _write_github_output(Path(args.github_output), {"build": "false"})
            case BuildPlan():
                _write_github_output(
                    Path(args.github_output),
                    {
                        "build": "true",
                        "slug": plan.slug,
                        "type": plan.article_type,
                        "file": plan.article_file.as_posix(),
                        "title": plan.title,
                        "labels": ",".join(plan.labels),
                        "runtime_image": plan.runtime_image,
                    },
                )
    print(json.dumps(plan.to_dict()))
    return 0


def _cmd_write_manifest(args: argparse.Namespace) -> int:
    labels = _parse_override_labels(args.labels)
    manifest = create_artifact_manifest(
        slug=args.slug,
        article_type=args.type,
        title=args.title,
        labels=labels,
        public_dir=Path(args.public_dir),
    )
    out_path = Path(args.output)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = out_path.with_name(f".{out_path.name}.{os.getpid()}.tmp")
    tmp_path.write_text(
        json.dumps(manifest.to_dict(), indent=2) + "\n", encoding="utf-8"
    )
    tmp_path.replace(out_path)
    print(json.dumps(manifest.to_dict()))
    return 0


def _cmd_verify_manifest(args: argparse.Namespace) -> int:
    manifest = verify_artifact_bundle(Path(args.artifact_dir), args.expected_slug)
    if args.github_output:
        _write_github_output(
            Path(args.github_output),
            {
                "slug": manifest.slug,
                "type": manifest.article_type,
                "title": manifest.title,
                "labels": ",".join(manifest.labels),
                "has_images": "true" if manifest.has_images else "false",
            },
        )
    print(json.dumps(manifest.to_dict()))
    return 0


def _cmd_check_versions(args: argparse.Namespace) -> int:
    policy = _load_policy(Path(args.runtimes))
    workflows_dir = Path(args.workflows_dir)
    if not workflows_dir.is_dir():
        raise PlanError(f"Workflows directory not found: {workflows_dir}")
    workflow_paths = sorted(
        list(workflows_dir.glob("*.yml")) + list(workflows_dir.glob("*.yaml"))
    )
    if not workflow_paths:
        raise PlanError(f"No workflow YAML files found in {workflows_dir}")
    drifts = check_workflow_versions(policy, workflow_paths)
    if drifts:
        for drift in drifts:
            print(f"ERROR: {drift.message}", file=sys.stderr)
        return 1
    print(f"Runtime policy verified across {len(workflow_paths)} workflow(s).")
    return 0


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)

    p_plan = subparsers.add_parser("plan", help="Resolve workflow build plan")
    p_plan.add_argument("--article-name", default="")
    p_plan.add_argument("--article-title", default="")
    p_plan.add_argument("--article-labels", default="")
    p_plan.add_argument("--repo-root", default=".")
    p_plan.add_argument("--runtimes", default="config/runtimes.json")
    p_plan.add_argument("--github-output", default="")

    p_write = subparsers.add_parser("write-manifest", help="Write artefact manifest")
    p_write.add_argument("--slug", required=True)
    p_write.add_argument("--type", required=True, choices=("md", "rmd"))
    p_write.add_argument("--title", required=True)
    p_write.add_argument("--labels", default="")
    p_write.add_argument("--public-dir", required=True)
    p_write.add_argument("--output", required=True)

    p_verify = subparsers.add_parser("verify-manifest", help="Verify artefact bundle")
    p_verify.add_argument("--artifact-dir", required=True)
    p_verify.add_argument("--expected-slug", required=True)
    p_verify.add_argument("--github-output", default="")

    p_check = subparsers.add_parser(
        "check-versions", help="Verify workflow container versions"
    )
    p_check.add_argument("--runtimes", default="config/runtimes.json")
    p_check.add_argument("--workflows-dir", default=".github/workflows")

    return parser


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entrypoint delegating to pure planning and validation stages."""
    args = _build_parser().parse_args(argv)
    try:
        match args.command:
            case "plan":
                return _cmd_plan(args)
            case "write-manifest":
                return _cmd_write_manifest(args)
            case "verify-manifest":
                return _cmd_verify_manifest(args)
            case "check-versions":
                return _cmd_check_versions(args)
            case other:
                raise PlanError(f"Unknown command: {other}")
    except PlanError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
