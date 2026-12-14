#!/usr/bin/make

# Markdown Articles - Root Makefile
# Delegates builds to individual article subfolders
# Find all article directories (those with a Makefile)
ARTICLES := $(patsubst %/Makefile,%,$(wildcard */Makefile))
ARTICLE_TARGET := $(or $(output),default)
SHELL    := /bin/bash

.PHONY: help archive clean image-annotate image-resize list-articles new-article update-links $(ARTICLES) $(ARTICLES:%=%-clean)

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
	@for tag in "archive/$(name)" "archive/$(name)-assets"; do \
		if git show-ref --verify --quiet "refs/tags/$${tag}"; then \
			echo "ERROR: slug '$(name)' is archived (local tag '$${tag}' exists)." >&2; \
			exit 1; \
		fi; \
	done
	@if git remote get-url origin >/dev/null 2>&1; then \
		if remote_tags=$$(git ls-remote --tags origin "refs/tags/archive/$(name)" "refs/tags/archive/$(name)-assets" 2>/dev/null); then \
			if [[ -n "$${remote_tags}" ]]; then \
				echo "ERROR: slug '$(name)' is archived on origin:" >&2; \
				echo "$${remote_tags}" >&2; \
				exit 1; \
			fi; \
		else \
			echo "Warning: unable to query origin for archived tags (offline?)." >&2; \
		fi; \
	fi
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
	for tag in "archive/$(name)" "archive/$(name)-assets"; do \
		if git show-ref --verify --quiet "refs/tags/$${tag}"; then \
			echo "ERROR: local tag '$${tag}' already exists." >&2; \
			exit 1; \
		fi; \
	done; \
	remote_tags=$$(git ls-remote --tags origin "refs/tags/archive/$(name)" "refs/tags/archive/$(name)-assets"); \
	if [[ -n "$${remote_tags}" ]]; then \
		echo "ERROR: archive tag already exists on origin:" >&2; \
		echo "$${remote_tags}" >&2; \
		exit 1; \
	fi; \
	has_assets=false; \
	if git ls-remote --exit-code --heads origin blog-assets >/dev/null 2>&1; then \
		git fetch --quiet --depth=1 origin blog-assets; \
		if [[ -n "$$(git ls-tree --name-only FETCH_HEAD -- "$(name)")" ]]; then \
			has_assets=true; \
		fi; \
	fi; \
	echo "Archiving article: $(name)"; \
	git tag -a "archive/$(name)" -m "archive: $(name)"; \
	if [[ "$${has_assets}" == "true" ]]; then \
		git tag -a "archive/$(name)-assets" FETCH_HEAD -m "archive: $(name) blog-assets"; \
	else \
		echo "Notice: no '$(name)/' assets on origin/blog-assets; skipping archive/$(name)-assets tag."; \
	fi; \
	git rm -r "$(name)"; \
	git commit -m "chore: archive $(name) (see tag archive/$(name))"; \
	git push origin main; \
	git push origin "archive/$(name)"; \
	if [[ "$${has_assets}" == "true" ]]; then \
		git push origin "archive/$(name)-assets"; \
	fi

$(ARTICLES:%=%-clean): ## Clean a specific article
	@echo "Cleaning article: $(@:%-clean=%)"
	$(MAKE) -C $(@:%-clean=%) clean

list-articles: ## List all articles
	@find * -type f -name 'article.*md' -printf '%TY-%Tm-%Td %TH:%TM %h %f\n' \
		| sort -r \
		| awk '$$3 !~ /files|test/ {sub(/^article\./, "", $$4); printf "%s %s %-3s %s\n", $$1, $$2, $$4, $$3}'

clean: $(ARTICLES:%=%-clean) ## Clean all articles
