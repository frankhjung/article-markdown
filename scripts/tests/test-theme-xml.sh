#!/usr/bin/env bash
# Offline validation tests for files/theme.xml and Markdown MathML config.

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

SCRIPT_DIR="$(CDPATH="" cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(CDPATH="" cd -- "${SCRIPT_DIR}/../.." && pwd -P)"
THEME_FILE="${REPO_ROOT}/files/theme.xml"
ARTICLE_MD_MK="${REPO_ROOT}/files/article_md.mk"
TMP_DIR="$(mktemp -d)"
readonly SCRIPT_DIR REPO_ROOT THEME_FILE ARTICLE_MD_MK TMP_DIR

# Remove temporary files created during Markdown MathML verification.
cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT INT TERM

# Emit a failure message to stderr and exit non-zero.
fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

# Emit a pass message for an individual test case.
pass() {
  printf 'PASS: %s\n' "$1"
}

# Verify required tools exist before running theme validations.
check_dependencies() {
  command -v python3 >/dev/null 2>&1 || fail "python3 is required"
}

# Validate files/theme.xml as well-formed XML via xmllint and Python ET.
test_theme_xml_well_formed() {
  if command -v xmllint >/dev/null 2>&1; then
    xmllint --noout "${THEME_FILE}" || fail "xmllint rejected files/theme.xml"
  fi
  python3 - "${THEME_FILE}" <<'PY' || fail "Python XML parser rejected theme.xml"
import sys
import xml.etree.ElementTree as ET

ET.parse(sys.argv[1])
PY
  pass "theme.xml is well-formed XML"
}

# Verify every $(var) token used in <b:skin> CSS resolves to a declared Variable.
test_skin_variables_declared() {
  python3 - "${THEME_FILE}" <<'PY' || fail "undeclared <b:skin> variable found"
import re
import sys
import xml.etree.ElementTree as ET

tree = ET.parse(sys.argv[1])
ns = {"b": "http://www.google.com/2005/gml/b"}
skin = tree.find(".//b:skin", ns)
if skin is None or not skin.text:
    raise SystemExit("Missing <b:skin> content")

skin_text = skin.text
marker = "<!-- Variable definitions -->"
start_idx = skin_text.find(marker)
if start_idx == -1:
    raise SystemExit("Missing Variable definitions block in <b:skin>")
end_idx = skin_text.find("*/", start_idx)
if end_idx == -1:
    raise SystemExit("Unterminated Variable definitions comment in <b:skin>")

var_block = skin_text[start_idx:end_idx]
css_body = skin_text[end_idx + 2:]

declared = set(re.findall(r'<Variable\b[^>]*\bname=["\']([^"\']+)["\']', var_block))
if not declared:
    raise SystemExit("No <Variable> declarations found")

suffixes = (".red", ".green", ".blue", ".transparent", ".family", ".size")
missing = set()
for expr in re.findall(r'\$\(([^)]+)\)', css_body):
    for token in re.findall(r'(?<![0-9A-Za-z_.])[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)*', expr):
        base = token
        for suffix in suffixes:
            if base.endswith(suffix):
                base = base[: -len(suffix)]
                break
        if base not in declared:
            missing.add(token)

if missing:
    raise SystemExit(f"Undeclared skin variables: {sorted(missing)}")
PY
  pass "all <b:skin> CSS variable references are declared"
}

# Ensure no external Google Fonts remain in theme.xml font Variables or links.
test_no_external_google_fonts() {
  python3 - "${THEME_FILE}" <<'PY' || fail "external Google Fonts found in theme.xml"
import re
import sys

content = open(sys.argv[1], encoding="utf-8").read()
if re.search(r'fonts\.(googleapis|gstatic)\.com', content, re.IGNORECASE):
    raise SystemExit("Google Fonts URL present in theme.xml")

forbidden = (
    "Damion",
    "Playfair Display",
    "Roboto",
    "Inter",
    "Open Sans",
    "Lato",
    "Merriweather",
    "Lora",
)
for match in re.finditer(r'<Variable\b[^>]*\btype=["\']font["\'][^>]*>', content):
    tag = match.group(0)
    for font in forbidden:
        if re.search(rf'\b{re.escape(font)}\b', tag, re.IGNORECASE):
            raise SystemExit(f"External font {font!r} found in {tag}")
PY
  pass "zero external Google Fonts in theme.xml"
}

# Verify exact 7 approved widgets and zero leftover AdSense widgets/scripts.
test_approved_widgets_and_no_adsense() {
  python3 - "${THEME_FILE}" <<'PY' || fail "widget inventory or AdSense check failed"
import re
import sys
import xml.etree.ElementTree as ET

content = open(sys.argv[1], encoding="utf-8").read()
if re.search(r'\b(AdSense|adsbygoogle|pagead2\.googlesyndication)\b', content):
    raise SystemExit("AdSense reference remains in theme.xml")

tree = ET.parse(sys.argv[1])
ns = {"b": "http://www.google.com/2005/gml/b"}
widget_ids = sorted(
    w.attrib["id"] for w in tree.findall(".//b:widget", ns) if "id" in w.attrib
)
expected = sorted([
    "Attribution1",
    "Blog1",
    "BlogArchive1",
    "BlogSearch1",
    "Header1",
    "Profile1",
    "ReportAbuse1",
])
if widget_ids != expected:
    raise SystemExit(f"Expected widgets {expected}, got {widget_ids}")
PY
  pass "widget inventory matches REQ-008 and zero AdSense remains"
}

# Ensure global MathJax is absent from theme.xml to avoid .Rmd v2/v3 clashes.
test_no_global_mathjax_in_theme() {
  if grep -Eqi 'MathJax\.js|tex-mml-chtml|cdn\.jsdelivr\.net/npm/mathjax' "${THEME_FILE}"; then
    fail "global MathJax script must not be loaded in files/theme.xml"
  fi
  pass "no global MathJax loader in theme.xml"
}

# Verify article_md.mk passes --math-method=mathml and Pandoc emits <math>.
test_markdown_mathml_enabled() {
  grep -Fq -- '--math-method=mathml' "${ARTICLE_MD_MK}" ||
    fail "files/article_md.mk must pass --math-method=mathml to Pandoc"

  if command -v pandoc >/dev/null 2>&1; then
    local -r sample_md="${TMP_DIR}/math.md"
    local -r sample_html="${TMP_DIR}/math.html"
    local -r pandoc_log="${TMP_DIR}/pandoc.log"
    cat <<'EOF' >"${sample_md}"
Inline $e^{i\pi}+1=0$.

$$\mathbf{v}_1$$
EOF
    pandoc --from=gfm --to=html5 --math-method=mathml "${sample_md}" \
      -o "${sample_html}" 2>"${pandoc_log}"
    if grep -Fq 'Deprecated:' "${pandoc_log}"; then
      cat "${pandoc_log}" >&2
      fail "Pandoc emitted deprecation warning for MathML flag"
    fi
    grep -Fq '<math' "${sample_html}" ||
      fail "Pandoc --math-method=mathml did not emit <math> elements"
  fi
  pass "Markdown MathML build flag verified"
}

main() {
  check_dependencies
  test_theme_xml_well_formed
  test_skin_variables_declared
  test_no_external_google_fonts
  test_approved_widgets_and_no_adsense
  test_no_global_mathjax_in_theme
  test_markdown_mathml_enabled
}

main "$@"
