#!/usr/bin/make

# Markdown Articles - Root Makefile
# Delegates builds to individual article subfolders
# Find all article directories (those with a Makefile)
ARTICLES := $(patsubst %/Makefile,%,$(wildcard */Makefile))
ARTICLE_TARGET := $(or $(output),default)
SHELL    := /bin/bash
SHELL_SCRIPTS := scripts/publish-blogger.sh scripts/publish-assets.sh scripts/slug-reservation.sh $(wildcard scripts/blogger/*.sh) $(wildcard scripts/tests/*.sh)
SHELL_TESTS := $(filter-out scripts/tests/test-rmd-payload.sh,$(sort $(wildcard scripts/tests/test-*.sh)))
PYTHON_SCRIPTS := scripts/publish_plan.py scripts/tests/test_publish_plan.py

.DELETE_ON_ERROR:

.PHONY: archive check clean help image-annotate image-resize list-articles new-article test test-python test-rmd-pipeline test-rmd-roundtrip test-shell test-theme update-links $(ARTICLES) $(ARTICLES:%=%-clean)

help: ## Show this help message
	@echo Markdown Articles Pipeline
	@echo ""
	@echo Available targets:
	@awk 'match($$0, /^([^[:space:]#].*):[[:space:]]*##[[:space:]]*(.*)$$/, m) {printf "  \033[1;36m%-30s\033[0m %s\n", m[1], m[2]}' $(MAKEFILE_LIST)
	@echo ""
	@echo Available articles:
	@$(foreach art,$(ARTICLES),printf "  - \033[1;33m%s\033[0m\n" "$(art)";)

$(ARTICLES): ## Build HTML for a specific article
	@echo "Building article: $@"
	$(MAKE) -C "$@" update-date $(ARTICLE_TARGET)

new-article: ## Create a new article with boilerplate (usage: make new-article name=path [type=md|rmd])
	@if [[ -z "$(name)" ]]; then \
		echo "ERROR: name is required."; \
		echo "Usage: make new-article name=<name> [type=md|rmd]"; \
		exit 1; \
	fi
	@if [[ -d "$(name)" ]]; then \
		echo "Article '$(name)' already exists!"; \
		exit 1; \
	fi
	@bash scripts/slug-reservation.sh assert --allow-offline "$(name)"
	@mkdir -p "$(name)"
	@if [[ "$(type)" = "rmd" ]]; then \
		cp files/article.Rmd "$(name)/article.Rmd"; \
		ln -f files/article_rmd.mk "$(name)/Makefile"; \
		ln -f files/make.R "$(name)/make.R"; \
	else \
		cp files/article.md "$(name)/article.md"; \
		ln -f files/article_md.mk "$(name)/Makefile"; \
	fi
	@mkdir -p "$(name)/files"
	@ln -f files/article.css "$(name)/files/article.css"
	@ln -f files/preamble.tex "$(name)/files/preamble.tex"
	@ln -f files/puppeteer.json "$(name)/files/puppeteer.json"
	@mkdir -p "$(name)/images"
	@cp images/banner.jpg "$(name)/images/banner.jpg"
	@git switch -c "$(name)"
	@echo "Article '$(name)' created successfully:"
	@find "$(name)/" -type f

image-annotate: ## Set copyright metadata on image (usage: make image-annotate image=path/to/banner.jpg)
	@if [[ -z "$(image)" ]]; then \
		echo "ERROR: image is required."; \
		echo "Usage: make image-annotate image=<path/to/image.jpg>"; \
		exit 1; \
	fi
	@if [[ ! -f "$(image)" ]]; then \
		echo "ERROR: file not found: $(image)"; \
		exit 1; \
	fi
	@YEAR=$$(date +%Y); \
	exiftool -overwrite_original -Copyright="© Frank H Jung $$YEAR" -Artist="Frank H Jung" "$(image)"; \
	echo "Annotated: $(image)"

image-resize: ## Resize and compress image to JPG (max 1600px wide) (usage: make image-resize image=path/to/banner.png)
	@if [[ -z "$(image)" ]]; then \
		echo "ERROR: image is required."; \
		echo "Usage: make image-resize image=<path/to/image.png>"; \
		exit 1; \
	fi
	@if [[ ! -f "$(image)" ]]; then \
		echo "ERROR: file not found: $(image)"; \
		exit 1; \
	fi
	@input="$(image)"; \
	output="$${input%.*}.jpg"; \
	magick "$$input" -resize '1600x>' -strip -quality 82 "$$output"; \
	echo "Resized: $$output"

update-links: ## Re-link shared files for all articles (useful if files are updated)
	@for art in $(ARTICLES); do \
		echo "Linking Makefile for $$art..."; \
		if [[ -f "$$art/article.Rmd" ]]; then \
			ln -f files/article_rmd.mk "$$art/Makefile"; \
			ln -f files/make.R "$$art/make.R"; \
		else \
			ln -f files/article_md.mk "$$art/Makefile"; \
		fi; \
		echo "Linking files for $$art..."; \
		mkdir -p "$$art/files"; \
		ln -f files/article.css "$$art/files/article.css"; \
		ln -f files/preamble.tex "$$art/files/preamble.tex"; \
		ln -f files/puppeteer.json "$$art/files/puppeteer.json"; \
	done

archive: ## Archive an article (usage: make archive name=article-name)
	@set -euo pipefail; \
	if [[ -z "$(name)" ]]; then \
		echo "ERROR: name is required." >&2; \
		echo "Usage: make archive name=<article-name>" >&2; \
		exit 1; \
	fi; \
	if [[ ! -d "$(name)" ]]; then \
		echo "ERROR: article not found: $(name)" >&2; \
		exit 1; \
	fi; \
	branch=$$(git rev-parse --abbrev-ref HEAD); \
	if [[ "$${branch}" != "main" ]]; then \
		echo "ERROR: make archive must be run on branch 'main' (current: '$${branch}')." >&2; \
		exit 1; \
	fi; \
	if [[ -n "$$(git status --porcelain)" ]]; then \
		echo "ERROR: working tree or index has uncommitted changes." >&2; \
		exit 1; \
	fi; \
	created_refs_raw="$$(bash scripts/slug-reservation.sh record "$(name)")"; \
	created_refs=(); \
	while IFS= read -r ref; do \
		[[ -n "$${ref}" ]] || continue; \
		created_refs+=("$${ref}"); \
	done <<< "$${created_refs_raw}"; \
	echo "Archiving article: $(name)"; \
	git rm -r "$(name)"; \
	git commit -m "chore: archive $(name) (see tag archive/$(name))"; \
	git push --atomic origin main "$${created_refs[@]}"

$(ARTICLES:%=%-clean): ## Clean a specific article
	@echo "Cleaning article: $(@:%-clean=%)"
	$(MAKE) -C $(@:%-clean=%) clean

list-articles: ## List all articles
	@find * -type f -name 'article.*md' -printf '%TY-%Tm-%Td %TH:%TM %h %f\n' \
		| sort -r \
		| awk '$$3 !~ /files|test/ {sub(/^article\./, "", $$4); printf "%s %s %-3s %s\n", $$1, $$2, $$4, $$3}'

clean: $(ARTICLES:%=%-clean) ## Clean all articles

check: ## Lint shell, Python, workflow versions, and R Markdown scripts
	@set -euo pipefail; \
	echo "Checking Bash syntax..."; \
	bash -n $(SHELL_SCRIPTS); \
	echo "Running ShellCheck..."; \
	shellcheck -x -S style $(SHELL_SCRIPTS); \
	if command -v shfmt >/dev/null 2>&1; then \
		echo "Checking formatting with shfmt..."; \
		shfmt -d -i 2 -ci $(SHELL_SCRIPTS); \
	else \
		echo "Skipping shfmt (not installed)."; \
	fi; \
	echo "Checking Python syntax..."; \
	python3 -m py_compile $(PYTHON_SCRIPTS); \
	if command -v ruff >/dev/null 2>&1; then \
		echo "Running ruff..."; \
		ruff check $(PYTHON_SCRIPTS); \
		ruff format --check $(PYTHON_SCRIPTS); \
	else \
		echo "Skipping ruff (not installed)."; \
	fi; \
	echo "Checking workflow runtime versions..."; \
	python3 scripts/publish_plan.py check-versions; \
	Rscript -e 'if (requireNamespace("lintr", quietly = TRUE)) { lints <- c(lintr::lint("files/make.R"), lintr::lint("scripts/tests/test-rmd-pipeline.R")); if (length(lints) > 0) { print(lints); quit(status = 1) } } else cat("Skipping lintr (not installed).\n")'; \
	echo "All checks passed."

test-python: ## Run offline Python unit and CLI tests
	@set -euo pipefail; \
	python3 -m unittest discover -s scripts/tests -p 'test_*.py' -v

test-shell: ## Run offline shell unit and integration tests
	@set -euo pipefail; \
	for test_script in $(SHELL_TESTS); do \
		bash "$$test_script"; \
	done

test-theme: ## Run offline Blogger theme and MathML validation tests
	@set -euo pipefail; \
	bash scripts/tests/test-theme-xml.sh

test-rmd-pipeline: ## Run offline R Markdown pipeline unit tests
	@set -euo pipefail; \
	Rscript scripts/tests/test-rmd-pipeline.R

test-rmd-roundtrip: ## Run R Markdown render to Blogger payload round-trip check
	@set -euo pipefail; \
	bash scripts/tests/test-rmd-payload.sh

test: test-shell test-python test-rmd-pipeline ## Run all offline tests
