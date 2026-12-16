"""Unit and CLI tests for scripts/publish_plan.py."""

from __future__ import annotations

import itertools
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPTS_DIR = REPO_ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from publish_plan import (
    ArtifactManifest,
    BuildPlan,
    PlanError,
    RuntimePolicy,
    SkipPlan,
    WorkflowInputs,
    build_workflow_plan,
    check_workflow_versions,
    create_artifact_manifest,
    detect_article_type,
    extract_front_matter,
    extract_workflow_images,
    format_github_outputs,
    parse_runtime_policy,
    resolve_metadata,
    verify_artifact_bundle,
)


class RuntimePolicyTests(unittest.TestCase):
    """Tests for parsing and validating runtime container policy."""

    def test_parse_valid_policy(self) -> None:
        """Accept valid pandoc and gnur container references."""
        raw = json.dumps(
            {
                "pandoc": "ghcr.io/frankhjung/pandoc:3.11",
                "gnur": "ghcr.io/frankhjung/gnur:4.6.2",
            }
        )
        policy = parse_runtime_policy(raw)
        self.assertEqual(
            policy,
            RuntimePolicy(
                pandoc="ghcr.io/frankhjung/pandoc:3.11",
                gnur="ghcr.io/frankhjung/gnur:4.6.2",
            ),
        )

    def test_reject_invalid_policy_shapes(self) -> None:
        """Reject non-object, missing keys, extra keys, empty, or untagged images."""
        invalid_payloads = [
            "[]",
            "not json",
            json.dumps({"pandoc": "ghcr.io/frankhjung/pandoc:3.11"}),
            json.dumps(
                {
                    "pandoc": "ghcr.io/frankhjung/pandoc:3.11",
                    "gnur": "ghcr.io/frankhjung/gnur:4.6.2",
                    "extra": "busybox:latest",
                }
            ),
            json.dumps({"pandoc": " ", "gnur": "ghcr.io/frankhjung/gnur:4.6.2"}),
            json.dumps(
                {
                    "pandoc": "ghcr.io/frankhjung/pandoc",
                    "gnur": "ghcr.io/frankhjung/gnur:4.6.2",
                }
            ),
            json.dumps(
                {
                    "pandoc": "ghcr.io/frankhjung/pandoc:",
                    "gnur": "ghcr.io/frankhjung/gnur:4.6.2",
                }
            ),
        ]
        for payload in invalid_payloads:
            with self.subTest(payload=payload), self.assertRaises(PlanError):
                parse_runtime_policy(payload)


class FrontMatterAndMetadataTests(unittest.TestCase):
    """Tests for front-matter extraction and metadata resolution."""

    def test_extract_front_matter_variants(self) -> None:
        """Support valid YAML mappings, missing headers, empty headers, and '...'."""
        self.assertEqual(extract_front_matter("No header here\n"), {})
        self.assertEqual(extract_front_matter("---\n---\nBody\n"), {})
        self.assertEqual(
            extract_front_matter("---\ntitle: Hello\ntags:\n  - a\n...\nBody\n"),
            {"title": "Hello", "tags": ["a"]},
        )

    def test_extract_front_matter_rejects_malformed(self) -> None:
        """Reject unterminated front matter or non-mapping YAML."""
        for text in ("---\ntitle: Unterminated\n", "---\n- a\n- b\n---\n"):
            with self.subTest(text=text), self.assertRaises(PlanError):
                extract_front_matter(text)

    def test_resolve_metadata_invariants_generative(self) -> None:
        """Verify title, tag, and override invariants across combinations."""
        fm_titles = ["  Base Title  ", "Alpha: Beta", "", "Line1\nLine2"]
        override_titles = ["", "  Override Title  ", "Bad\rTitle"]
        fm_tags_cases: list[object] = [
            None,
            [],
            [" r ", "stats"],
            ["bad,tag"],
            ["  "],
            "not-a-list",
        ]
        override_labels_cases = ["", " one , , two ", "three"]

        for fm_title, ov_title, fm_tags, ov_labels in itertools.product(
            fm_titles, override_titles, fm_tags_cases, override_labels_cases
        ):
            meta: dict[str, object] = {"title": fm_title}
            if fm_tags is not None:
                meta["tags"] = fm_tags

            tags_valid = fm_tags is None or (
                isinstance(fm_tags, list)
                and all(
                    isinstance(t, str)
                    and bool(t.strip())
                    and "," not in t
                    and "\n" not in t
                    and "\r" not in t
                    for t in fm_tags
                )
            )
            effective_title = ov_title.strip() if ov_title.strip() else fm_title.strip()
            title_valid = (
                bool(effective_title)
                and "\n" not in effective_title
                and "\r" not in effective_title
            )

            if not tags_valid or not title_valid:
                with self.assertRaises(PlanError):
                    resolve_metadata(meta, ov_title, ov_labels, Path("article.md"))
            else:
                title, labels = resolve_metadata(
                    meta, ov_title, ov_labels, Path("article.md")
                )
                self.assertEqual(title, effective_title)
                self.assertNotIn("\n", title)
                self.assertNotIn("\r", title)
                self.assertTrue(all(lbl == lbl.strip() and lbl for lbl in labels))
                self.assertTrue(all("," not in lbl for lbl in labels))
                if ov_labels.strip():
                    expected = tuple(
                        part.strip() for part in ov_labels.split(",") if part.strip()
                    )
                    self.assertEqual(labels, expected)


class WorkflowPlanTests(unittest.TestCase):
    """Tests for article detection and workflow BuildPlan generation."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.policy = RuntimePolicy(
            pandoc="ghcr.io/frankhjung/pandoc:3.11",
            gnur="ghcr.io/frankhjung/gnur:4.6.2",
        )

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_empty_inputs_produce_skip_plan(self) -> None:
        """All-empty workflow inputs produce SkipPlan without touching disk."""
        plan = build_workflow_plan(
            WorkflowInputs(article_name="", article_title="", article_labels=""),
            self.root,
            self.policy,
        )
        self.assertEqual(plan, SkipPlan())

    def test_overrides_without_article_name_rejected(self) -> None:
        """Overrides without article_name fail closed."""
        with self.assertRaises(PlanError):
            build_workflow_plan(
                WorkflowInputs(article_name="", article_title="T", article_labels=""),
                self.root,
                self.policy,
            )

    def test_detect_article_type_rejects_missing_and_dual_manuscripts(self) -> None:
        """Reject missing article, missing manuscript, and dual md+Rmd folders."""
        with self.assertRaises(PlanError):
            detect_article_type(self.root, "missing")

        empty_dir = self.root / "empty-art"
        empty_dir.mkdir()
        with self.assertRaises(PlanError):
            detect_article_type(self.root, "empty-art")

        dual_dir = self.root / "dual-art"
        dual_dir.mkdir()
        (dual_dir / "article.md").write_text("---\ntitle: A\n---\n", encoding="utf-8")
        (dual_dir / "article.Rmd").write_text("---\ntitle: B\n---\n", encoding="utf-8")
        with self.assertRaises(PlanError):
            detect_article_type(self.root, "dual-art")

    def test_build_workflow_plan_md_and_rmd(self) -> None:
        """Build complete BuildPlan with runtime image for md and rmd articles."""
        md_dir = self.root / "demo-md"
        md_dir.mkdir()
        (md_dir / "article.md").write_text(
            "---\ntitle: Demo MD\ntags:\n  - linux\n  - bash\n---\nBody\n",
            encoding="utf-8",
        )
        md_plan = build_workflow_plan(
            WorkflowInputs("demo-md", "", ""),
            self.root,
            self.policy,
        )
        self.assertEqual(
            md_plan,
            BuildPlan(
                slug="demo-md",
                article_type="md",
                article_file=Path("demo-md/article.md"),
                title="Demo MD",
                labels=("linux", "bash"),
                runtime_image="ghcr.io/frankhjung/pandoc:3.11",
            ),
        )

        rmd_dir = self.root / "demo-rmd"
        rmd_dir.mkdir()
        (rmd_dir / "article.Rmd").write_text(
            "---\ntitle: Demo Rmd\ntags:\n  - r\n---\nBody\n",
            encoding="utf-8",
        )
        rmd_plan = build_workflow_plan(
            WorkflowInputs("demo-rmd", "Custom Rmd", "stats, r"),
            self.root,
            self.policy,
        )
        self.assertEqual(
            rmd_plan,
            BuildPlan(
                slug="demo-rmd",
                article_type="rmd",
                article_file=Path("demo-rmd/article.Rmd"),
                title="Custom Rmd",
                labels=("stats", "r"),
                runtime_image="ghcr.io/frankhjung/gnur:4.6.2",
            ),
        )


class ArtifactManifestTests(unittest.TestCase):
    """Tests for Build Artefact manifest creation and fail-closed verification."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _write_html(self, target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        (target / "article.html").write_text(
            "<html><body>Hi</body></html>", encoding="utf-8"
        )

    def test_round_trip_md_and_rmd_with_and_without_images(self) -> None:
        """Create and verify manifests for md, rmd-no-images, and rmd-with-images."""
        md_dir = self.root / "md-bundle"
        self._write_html(md_dir)
        md_manifest = create_artifact_manifest(
            slug="md-art",
            article_type="md",
            title="MD Title",
            labels=("a", "b"),
            public_dir=md_dir,
        )
        self.assertFalse(md_manifest.has_images)
        (md_dir / "manifest.json").write_text(
            json.dumps(md_manifest.to_dict()), encoding="utf-8"
        )
        self.assertEqual(verify_artifact_bundle(md_dir, "md-art"), md_manifest)

        rmd_plain = self.root / "rmd-plain"
        self._write_html(rmd_plain)
        plain_manifest = create_artifact_manifest(
            slug="rmd-plain",
            article_type="rmd",
            title="R Plain",
            labels=(),
            public_dir=rmd_plain,
        )
        self.assertFalse(plain_manifest.has_images)
        (rmd_plain / "manifest.json").write_text(
            json.dumps(plain_manifest.to_dict()), encoding="utf-8"
        )
        self.assertEqual(verify_artifact_bundle(rmd_plain, "rmd-plain"), plain_manifest)

        rmd_img = self.root / "rmd-img"
        self._write_html(rmd_img)
        (rmd_img / "images").mkdir()
        (rmd_img / "images" / "plot.png").write_bytes(b"png")
        img_manifest = create_artifact_manifest(
            slug="rmd-img",
            article_type="rmd",
            title="R Img",
            labels=("r",),
            public_dir=rmd_img,
        )
        self.assertTrue(img_manifest.has_images)
        (rmd_img / "manifest.json").write_text(
            json.dumps(img_manifest.to_dict()), encoding="utf-8"
        )
        self.assertEqual(verify_artifact_bundle(rmd_img, "rmd-img"), img_manifest)

    def test_verify_rejects_corrupt_or_mismatched_bundles(self) -> None:
        """Fail closed on missing files, slug mismatch, and image inconsistencies."""
        bundle = self.root / "bad"
        self._write_html(bundle)
        valid = ArtifactManifest(
            slug="demo",
            article_type="rmd",
            title="Demo",
            labels=("x",),
            has_images=False,
        )
        (bundle / "manifest.json").write_text(
            json.dumps(valid.to_dict()), encoding="utf-8"
        )

        # Slug mismatch
        with self.assertRaises(PlanError):
            verify_artifact_bundle(bundle, "other")

        # Missing or empty article.html
        (bundle / "article.html").write_text("   ", encoding="utf-8")
        with self.assertRaises(PlanError):
            verify_artifact_bundle(bundle, "demo")
        (bundle / "article.html").unlink()
        with self.assertRaises(PlanError):
            verify_artifact_bundle(bundle, "demo")
        self._write_html(bundle)

        # has_images=False with stray image file
        (bundle / "images").mkdir()
        (bundle / "images" / "stray.png").write_bytes(b"1")
        with self.assertRaises(PlanError):
            verify_artifact_bundle(bundle, "demo")

        # md bundle with images/
        md_manifest = ArtifactManifest("demo", "md", "Demo", (), True)
        (bundle / "manifest.json").write_text(
            json.dumps(md_manifest.to_dict()), encoding="utf-8"
        )
        with self.assertRaises(PlanError):
            verify_artifact_bundle(bundle, "demo")

        # has_images=True with missing/empty images/
        rmd_img = ArtifactManifest("demo", "rmd", "Demo", (), True)
        (bundle / "manifest.json").write_text(
            json.dumps(rmd_img.to_dict()), encoding="utf-8"
        )
        (bundle / "images" / "stray.png").unlink()
        with self.assertRaises(PlanError):
            verify_artifact_bundle(bundle, "demo")
        (bundle / "images").rmdir()
        with self.assertRaises(PlanError):
            verify_artifact_bundle(bundle, "demo")

        # Malformed JSON and missing fields
        (bundle / "manifest.json").write_text("{bad", encoding="utf-8")
        with self.assertRaises(PlanError):
            verify_artifact_bundle(bundle, "demo")
        (bundle / "manifest.json").write_text('{"slug":"demo"}', encoding="utf-8")
        with self.assertRaises(PlanError):
            verify_artifact_bundle(bundle, "demo")


class WorkflowVersionParityTests(unittest.TestCase):
    """Tests for single-source runtime version drift detection."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.wf_dir = Path(self._tmp.name)
        self.policy = RuntimePolicy(
            pandoc="ghcr.io/frankhjung/pandoc:3.11",
            gnur="ghcr.io/frankhjung/gnur:4.6.2",
        )

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_extract_and_check_matching_workflows(self) -> None:
        """Accept workflows whose container images match RuntimePolicy."""
        (self.wf_dir / "publish.yml").write_text(
            """
name: publish
jobs:
  build_md:
    runs-on: ubuntu-latest
    steps:
      - uses: docker://ghcr.io/frankhjung/pandoc:3.11
  build_rmd:
    runs-on: ubuntu-latest
    steps:
      - uses: docker://ghcr.io/frankhjung/gnur:4.6.2
""",
            encoding="utf-8",
        )
        (self.wf_dir / "ci.yml").write_text(
            """
name: ci
jobs:
  rmd:
    container:
      image: ghcr.io/frankhjung/gnur:4.6.2
    steps:
      - run: echo ok
""",
            encoding="utf-8",
        )
        images = extract_workflow_images(sorted(self.wf_dir.glob("*.yml")))
        self.assertEqual(len(images), 3)
        self.assertEqual(
            check_workflow_versions(self.policy, sorted(self.wf_dir.glob("*.yml"))),
            [],
        )

    def test_detects_drifted_unmanaged_and_unused_images(self) -> None:
        """Report drifted tags, unmanaged container images, and unused policy keys."""
        (self.wf_dir / "publish.yml").write_text(
            """
name: publish
jobs:
  build_md:
    steps:
      - uses: docker://ghcr.io/frankhjung/pandoc:3.1.11.1
  extra:
    container: alpine:3.20
    steps:
      - uses: docker://unknown/tool:1.0
""",
            encoding="utf-8",
        )
        drifts = check_workflow_versions(self.policy, sorted(self.wf_dir.glob("*.yml")))
        messages = "\n".join(d.message for d in drifts)
        self.assertIn("3.1.11.1", messages)
        self.assertIn("alpine:3.20", messages)
        self.assertIn("unknown/tool:1.0", messages)
        self.assertIn("gnur", messages)

    def test_live_repo_workflows_match_runtime_policy(self) -> None:
        """Verify live .github/workflows files match config/runtimes.json."""
        policy_path = REPO_ROOT / "config" / "runtimes.json"
        policy = parse_runtime_policy(policy_path.read_text(encoding="utf-8"))
        workflows = sorted((REPO_ROOT / ".github" / "workflows").glob("*.yml"))
        self.assertEqual(check_workflow_versions(policy, workflows), [])


class OutputFormattingAndCLITests(unittest.TestCase):
    """Tests for GitHub Output formatting and CLI subcommands."""

    def test_format_github_outputs_handles_special_characters(self) -> None:
        """Use unique heredoc delimiters so quotes and colons pass verbatim."""
        rendered = format_github_outputs(
            {"title": 'A "Quoted": Title', "labels": "a,b", "build": "true"}
        )
        self.assertIn("title<<EOF_", rendered)
        self.assertIn('A "Quoted": Title', rendered)
        self.assertIn("labels<<EOF_", rendered)

    def test_cli_end_to_end(self) -> None:
        """Exercise plan, write-manifest, verify-manifest, and check-versions CLI."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "runtimes.json").write_text(
                json.dumps(
                    {
                        "pandoc": "ghcr.io/frankhjung/pandoc:3.11",
                        "gnur": "ghcr.io/frankhjung/gnur:4.6.2",
                    }
                ),
                encoding="utf-8",
            )
            art = root / "sample-art"
            art.mkdir()
            (art / "article.Rmd").write_text(
                '---\ntitle: "Sample: Title"\ntags:\n  - r\n  - stats\n---\n',
                encoding="utf-8",
            )
            gh_plan = root / "gh_plan.txt"
            plan_proc = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPTS_DIR / "publish_plan.py"),
                    "plan",
                    "--article-name",
                    "sample-art",
                    "--repo-root",
                    str(root),
                    "--runtimes",
                    str(root / "runtimes.json"),
                    "--github-output",
                    str(gh_plan),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(plan_proc.returncode, 0, plan_proc.stderr)
            plan_json = json.loads(plan_proc.stdout)
            self.assertEqual(plan_json["type"], "rmd")
            self.assertEqual(plan_json["title"], "Sample: Title")
            self.assertIn("build<<EOF_", gh_plan.read_text(encoding="utf-8"))

            pub = art / "public"
            (pub / "images").mkdir(parents=True)
            (pub / "article.html").write_text(
                "<html><body>Ok</body></html>", encoding="utf-8"
            )
            (pub / "images" / "fig.png").write_bytes(b"png")

            manifest_path = pub / "manifest.json"
            write_proc = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPTS_DIR / "publish_plan.py"),
                    "write-manifest",
                    "--slug",
                    "sample-art",
                    "--type",
                    "rmd",
                    "--title",
                    "Sample: Title",
                    "--labels",
                    "r,stats",
                    "--public-dir",
                    str(pub),
                    "--output",
                    str(manifest_path),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(write_proc.returncode, 0, write_proc.stderr)

            gh_verify = root / "gh_verify.txt"
            verify_proc = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPTS_DIR / "publish_plan.py"),
                    "verify-manifest",
                    "--artifact-dir",
                    str(pub),
                    "--expected-slug",
                    "sample-art",
                    "--github-output",
                    str(gh_verify),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(verify_proc.returncode, 0, verify_proc.stderr)
            verify_json = json.loads(verify_proc.stdout)
            self.assertTrue(verify_json["has_images"])
            verify_out = gh_verify.read_text(encoding="utf-8")
            self.assertIn("has_images<<EOF_", verify_out)
            self.assertIn("true", verify_out)

            check_proc = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPTS_DIR / "publish_plan.py"),
                    "check-versions",
                    "--runtimes",
                    str(REPO_ROOT / "config" / "runtimes.json"),
                    "--workflows-dir",
                    str(REPO_ROOT / ".github" / "workflows"),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(check_proc.returncode, 0, check_proc.stderr)


if __name__ == "__main__":
    unittest.main()
