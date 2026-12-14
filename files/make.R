#!/usr/bin/env R

# Render R markdown (Rmd) to HTML or PDF.
#
# Usage:
#   R --quiet --slave --vanilla --file=make.R \
#     --args <source.Rmd> <output.(html|pdf)>

# load packages
require(rmarkdown)

ensure_output_dir <- function(path) {
  out_dir <- dirname(path)
  if (!dir.exists(out_dir) && out_dir != ".") {
    dir.create(out_dir, recursive = TRUE)
  }
}

# Work around rmarkdown emitting deprecated --mathjax on Pandoc >= 3.11.
mathjax_config <- function() {
  if (pandoc_available("3.11")) {
    mathjax_url <- paste0(
      "https://mathjax.rstudio.com/latest/MathJax.js",
      "?config=TeX-AMS-MML_HTMLorMML"
    )
    list(
      mathjax = NULL,
      pandoc_args = c(
        "--math-method=mathjax",
        pandoc_variable_arg("mathjax-url", mathjax_url)
      )
    )
  } else {
    list(mathjax = "default", pandoc_args = NULL)
  }
}

create_css_header <- function(css_path) {
  css_header <- tempfile(fileext = ".html")
  css_lines <- readLines(css_path, warn = FALSE)
  writeLines(
    c('<style type="text/css">', css_lines, "</style>"),
    css_header
  )
  css_header
}

regular_files <- function(dir_path) {
  if (!dir.exists(dir_path)) {
    return(character(0))
  }
  paths <- list.files(dir_path, full.names = TRUE)
  paths[!file.info(paths)$isdir]
}

stage_images <- function(out_dir, files_dir_name) {
  img_out_dir <- file.path(out_dir, "images")
  fig_dir <- file.path(out_dir, files_dir_name, "figure-html")

  static_paths <- regular_files("images")
  plot_paths <- regular_files(fig_dir)
  collisions <- intersect(basename(static_paths), basename(plot_paths))
  if (length(collisions) > 0) {
    stop(
      "Image filename collision between images/ and generated plots: ",
      paste(collisions, collapse = ", "),
      call. = FALSE
    )
  }

  unlink(img_out_dir, recursive = TRUE)
  dir.create(img_out_dir, recursive = TRUE, showWarnings = FALSE)
  if (length(static_paths) > 0) {
    file.copy(static_paths, img_out_dir, overwrite = TRUE)
  }
  if (length(plot_paths) > 0) {
    file.copy(plot_paths, img_out_dir, overwrite = TRUE)
  }
  unlink(file.path(out_dir, files_dir_name), recursive = TRUE)
  img_out_dir
}

image_url_prefix <- function() {
  base_url <- sub("/+$", "", Sys.getenv("IMAGE_BASE_URL", unset = ""))
  if (nzchar(base_url)) {
    paste0(base_url, "/images/")
  } else {
    "images/"
  }
}

rewrite_image_sources <- function(html_lines, img_prefix, files_dir_name) {
  html_lines <- gsub(
    'src="([^"]*/)?images/([^"/]+)"',
    paste0('src="', img_prefix, '\\2"'),
    html_lines
  )
  fig_pattern <- paste0(
    'src="([^"]*/)?', files_dir_name, '/figure-html/([^"/]+)"'
  )
  gsub(fig_pattern, paste0('src="', img_prefix, '\\2"'), html_lines)
}

validate_image_sources <- function(
  html_lines,
  img_prefix,
  img_out_dir,
  files_dir_name
) {
  html_text <- paste(html_lines, collapse = "\n")
  img_tags <- regmatches(
    html_text,
    gregexpr('<img\\b[^>]*\\ssrc="[^"]+"', html_text, perl = TRUE)
  )[[1]]
  img_srcs <- sub('.*\\ssrc="([^"]+)"$', "\\1", img_tags)

  unrewritten <- startsWith(img_srcs, "/") |
    grepl(paste0(files_dir_name, "/"), img_srcs, fixed = TRUE) |
    grepl("article_files/", img_srcs, fixed = TRUE)
  bad_srcs <- img_srcs[unrewritten]
  if (length(bad_srcs) > 0) {
    stop(
      "Unrewritten local or absolute <img> src path(s): ",
      paste(bad_srcs, collapse = ", "),
      call. = FALSE
    )
  }

  managed_srcs <- img_srcs[startsWith(img_srcs, img_prefix)]
  referenced_files <- substr(
    managed_srcs,
    nchar(img_prefix) + 1L,
    nchar(managed_srcs)
  )
  missing_files <- setdiff(referenced_files, list.files(img_out_dir))
  if (length(missing_files) > 0) {
    stop(
      "Referenced image(s) missing from ", img_out_dir, ": ",
      paste(missing_files, collapse = ", "),
      call. = FALSE
    )
  }
}

normalize_rmd_html <- function(html_lines) {
  html_text <- paste(html_lines, collapse = "\n")
  html_text <- gsub(
    paste0(
      '<script\\b[^>]*\\bsrc="[^"]*header-attrs\\.js"[^>]*>',
      "\\s*</script>\\s*\n?"
    ),
    "",
    html_text,
    perl = TRUE
  )

  has_title_header <- grepl(
    '<header\\b[^>]*\\bid="title-block-header"',
    html_text,
    perl = TRUE
  )
  if (!has_title_header) {
    header_item <- paste0(
      '<h[1-6]\\b[^>]*\\bclass="[^"]*\\b',
      '(?:title|subtitle|author|date)\\b[^"]*"[^>]*>[\\s\\S]*?</h[1-6]>'
    )
    header_pattern <- paste0(
      "(<body\\b[^>]*>)\\s*(",
      header_item,
      "(?:\\s*",
      header_item,
      ")*)"
    )
    html_text <- sub(
      header_pattern,
      '\\1\n<header id="title-block-header">\n\\2\n</header>\n',
      html_text,
      perl = TRUE
    )
  }

  strsplit(html_text, "\n", fixed = TRUE)[[1]]
}

render_html <- function(source_file, output_file) {
  out_dir <- dirname(output_file)
  files_dir_name <- paste0(
    tools::file_path_sans_ext(basename(output_file)),
    "_files"
  )
  css_header <- create_css_header("files/article.css")
  on.exit(unlink(css_header), add = TRUE)

  mj <- mathjax_config()
  render(
    source_file,
    html_document(
      css = NULL,
      theme = NULL,
      highlight = NULL,
      self_contained = FALSE,
      includes = includes(in_header = css_header),
      mathjax = mj$mathjax,
      pandoc_args = mj$pandoc_args
    ),
    output_file = output_file
  )

  img_out_dir <- stage_images(out_dir, files_dir_name)
  img_prefix <- image_url_prefix()
  html_lines <- readLines(output_file, warn = FALSE)
  html_lines <- rewrite_image_sources(html_lines, img_prefix, files_dir_name)
  validate_image_sources(html_lines, img_prefix, img_out_dir, files_dir_name)
  html_lines <- normalize_rmd_html(html_lines)
  writeLines(html_lines, output_file)
}

# require parameters: source file and output file
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2) {
  stop("Usage: make.R <source.Rmd> <output.(html|pdf)>", call. = FALSE)
}

source_file <- args[1]
output_file <- args[2]
ensure_output_dir(output_file)

if (endsWith(output_file, ".html")) {
  render_html(source_file, output_file)
} else if (endsWith(output_file, ".pdf")) {
  # Use standard LaTeX PDF rendering to honour preamble.tex
  render(source_file, pdf_document(
    toc = TRUE,
    toc_depth = 3,
    includes = includes(in_header = "files/preamble.tex")
  ), output_file = output_file)
} else {
  stop("ERROR: output must end with .html or .pdf", call. = FALSE)
}
