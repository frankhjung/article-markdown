#!/usr/bin/env R

# Render R markdown (Rmd) to HTML or PDF.
#
# Usage:
#   R --quiet --slave --vanilla --file=make.R \
#     --args <source.Rmd> <output.(html|pdf)>

# Ensure the parent output directory exists.
ensure_output_dir <- function(path) {
  out_dir <- dirname(path)
  if (!dir.exists(out_dir) && out_dir != ".") {
    dir.create(out_dir, recursive = TRUE)
  }
  invisible(NULL)
}

# Validate IMAGE_BASE_URL and derive the managed image source prefix.
image_url_prefix <- function(
  raw_value = Sys.getenv("IMAGE_BASE_URL", unset = "")
) {
  if (!nzchar(raw_value)) {
    return("images/")
  }
  if (grepl("[[:space:]?#]", raw_value)) {
    stop("IMAGE_BASE_URL must not contain whitespace, '?' or '#'",
         call. = FALSE)
  }
  if (!grepl("^https://[^/[:space:]?#]+", raw_value)) {
    stop("IMAGE_BASE_URL must start with https:// and include a host",
         call. = FALSE)
  }
  rel <- sub("/+$", "", sub("^https://", "", raw_value))
  parts <- strsplit(rel, "/", fixed = TRUE)[[1]]
  if (any(parts %in% c("", ".", ".."))) {
    stop("IMAGE_BASE_URL contains an unsafe path", call. = FALSE)
  }
  paste0("https://", rel, "/images/")
}

# Build MathJax arguments compatible with Pandoc 3.11+.
mathjax_config <- function() {
  if (!requireNamespace("rmarkdown", quietly = TRUE)) {
    stop("rmarkdown is required for R Markdown rendering", call. = FALSE)
  }
  if (rmarkdown::pandoc_available("3.11")) {
    mathjax_url <- paste0(
      "https://mathjax.rstudio.com/latest/MathJax.js",
      "?config=TeX-AMS-MML_HTMLorMML"
    )
    list(
      mathjax = NULL,
      pandoc_args = c(
        "--math-method=mathjax",
        rmarkdown::pandoc_variable_arg("mathjax-url", mathjax_url)
      )
    )
  } else {
    list(mathjax = "default", pandoc_args = NULL)
  }
}

# Wrap an external CSS stylesheet in an HTML <style> header file.
create_css_header <- function(css_path) {
  css_header <- tempfile(fileext = ".html")
  css_lines <- readLines(css_path, warn = FALSE)
  writeLines(c('<style type="text/css">', css_lines, "</style>"), css_header)
  css_header
}

# List regular non-directory files inside a directory.
regular_files <- function(dir_path) {
  if (!dir.exists(dir_path)) {
    return(character(0))
  }
  paths <- list.files(dir_path, full.names = TRUE)
  if (length(paths) == 0L) {
    return(character(0))
  }
  info <- file.info(paths)
  paths[!is.na(info$isdir) & !info$isdir]
}

# Stage static and generated plot images into <stage_dir>/images.
stage_images <- function(stage_dir, files_dir_name) {
  img_out_dir <- file.path(stage_dir, "images")
  fig_dir <- file.path(stage_dir, files_dir_name, "figure-html")

  static_paths <- regular_files("images")
  plot_paths <- regular_files(fig_dir)
  collisions <- intersect(basename(static_paths), basename(plot_paths))
  if (length(collisions) > 0L) {
    stop(
      "Image filename collision between images/ and generated plots: ",
      paste(collisions, collapse = ", "),
      call. = FALSE
    )
  }

  dir.create(img_out_dir, recursive = TRUE, showWarnings = FALSE)
  if (length(static_paths) > 0L &&
        !all(file.copy(static_paths, img_out_dir, overwrite = TRUE))) {
    stop("Could not stage static files from images/", call. = FALSE)
  }
  if (length(plot_paths) > 0L &&
        !all(file.copy(plot_paths, img_out_dir, overwrite = TRUE))) {
    stop("Could not stage generated plots from ", fig_dir, call. = FALSE)
  }
  img_out_dir
}

# Wrap leading metadata headings inside <header id="title-block-header">.
wrap_title_header <- function(document) {
  bodies <- xml2::xml_find_all(document, ".//body")
  if (length(bodies) != 1L) {
    stop("Rendered HTML must contain exactly one body", call. = FALSE)
  }
  body <- bodies[[1]]
  if (length(xml2::xml_find_all(body, ".//header[@id='title-block-header']")) >
        0L) {
    return(document)
  }

  children <- xml2::xml_children(body)
  if (length(children) == 0L) {
    return(document)
  }

  is_meta <- vapply(children, function(node) {
    cls <- xml2::xml_attr(node, "class")
    tokens <- if (is.na(cls)) {
      character(0)
    } else {
      strsplit(trimws(cls), "[[:space:]]+")[[1]]
    }
    xml2::xml_name(node) %in% paste0("h", 1:6) &&
      any(tokens %in% c("title", "subtitle", "author", "date"))
  }, logical(1))

  first_non_meta <- which(!is_meta)
  count <- if (length(first_non_meta) == 0L) {
    length(children)
  } else {
    first_non_meta[[1]] - 1L
  }
  if (count == 0L) {
    return(document)
  }

  metadata_nodes <- children[seq_len(count)]
  header <- xml2::xml_add_sibling(
    metadata_nodes[[1]],
    "header",
    .where = "before"
  )
  xml2::xml_attr(header, "id") <- "title-block-header"
  invisible(lapply(metadata_nodes, function(node) {
    xml2::xml_add_child(header, node)
    xml2::xml_remove(node)
  }))
  document
}

# Rewrite managed <img> src attributes outside <pre> blocks.
rewrite_image_sources <- function(document, img_prefix, files_dir_name) {
  escaped_dir <- gsub(
    "([.^$*+?()\\[\\]{}\\\\|])", "\\\\\\1", files_dir_name, perl = TRUE
  )
  fig_re <- paste0("^(.*/)?", escaped_dir, "/figure-html/([^/]+)$")
  images <- xml2::xml_find_all(document, ".//img[not(ancestor::pre)]")

  invisible(lapply(images, function(image) {
    src <- xml2::xml_attr(image, "src")
    if (is.na(src) || !nzchar(src) ||
          grepl("^[A-Za-z][A-Za-z0-9+.-]*:", src) ||
          grepl("(^|/)\\.\\.(/|$)", src)) {
      return(NULL)
    }
    img_match <- regmatches(src, regexec("^(.*/)?images/([^/]+)$", src))[[1]]
    fig_match <- regmatches(src, regexec(fig_re, src))[[1]]
    filename <- if (length(img_match) > 2L) {
      img_match[[3]]
    } else if (length(fig_match) > 2L) {
      fig_match[[3]]
    } else {
      NULL
    }
    if (!is.null(filename)) {
      xml2::xml_attr(image, "src") <- paste0(img_prefix, filename)
    }
    NULL
  }))
  document
}

# Apply pure DOM normalisations to rendered R Markdown HTML.
transform_rmd_dom <- function(document, img_prefix, files_dir_name) {
  scripts <- xml2::xml_find_all(document, ".//script")
  srcs <- xml2::xml_attr(scripts, "src")
  to_remove <- !is.na(srcs) & grepl("header-attrs\\.js", srcs)
  if (any(to_remove)) {
    xml2::xml_remove(scripts[to_remove])
  }
  document |>
    wrap_title_header() |>
    rewrite_image_sources(img_prefix, files_dir_name)
}

# Validate Rmd-specific DOM and staged image invariants.
validate_rmd_dom <- function(document, img_prefix, staged_images,
                             files_dir_name) {
  bodies <- xml2::xml_find_all(document, ".//body")
  if (length(bodies) != 1L) {
    stop("Validation failed: expected exactly one <body>", call. = FALSE)
  }
  headers <- xml2::xml_find_all(
    bodies[[1]], ".//header[@id='title-block-header']"
  )
  if (length(headers) != 1L) {
    stop("Validation failed: expected single title-block header",
         call. = FALSE)
  }

  scripts <- xml2::xml_find_all(document, ".//script")
  script_srcs <- xml2::xml_attr(scripts, "src")
  if (any(!is.na(script_srcs) & grepl("header-attrs\\.js", script_srcs))) {
    stop("Validation failed: header-attrs.js script remains", call. = FALSE)
  }

  srcs <- xml2::xml_attr(
    xml2::xml_find_all(document, ".//img[not(ancestor::pre)]"),
    "src"
  )
  if (any(is.na(srcs) | !nzchar(srcs))) {
    stop("Validation failed: <img> must have a non-empty src", call. = FALSE)
  }

  unrewritten <- startsWith(srcs, "/") |
    grepl("..", srcs, fixed = TRUE) |
    startsWith(srcs, paste0(files_dir_name, "/")) |
    startsWith(srcs, "article_files/")
  if (any(unrewritten)) {
    stop(
      "Validation failed: unrewritten local <img> src ",
      paste(srcs[unrewritten], collapse = ", "),
      call. = FALSE
    )
  }

  managed <- srcs[startsWith(srcs, img_prefix)]
  files <- substr(managed, nchar(img_prefix) + 1L, nchar(managed))
  staged <- basename(regular_files(staged_images))
  invalid <- !nzchar(files) | grepl("/", files, fixed = TRUE) |
    !(files %in% staged)
  if (any(invalid)) {
    stop(
      "Validation failed: missing staged image ",
      paste(managed[invalid], collapse = ", "),
      call. = FALSE
    )
  }
  TRUE
}

# Compile an R Markdown source file to HTML via the staged pipeline.
render_html <- function(source_file, output_file) {
  if (!requireNamespace("xml2", quietly = TRUE)) {
    stop("xml2 is required for R Markdown HTML transforms", call. = FALSE)
  }
  if (!requireNamespace("rmarkdown", quietly = TRUE)) {
    stop("rmarkdown is required for R Markdown rendering", call. = FALSE)
  }

  img_prefix <- image_url_prefix()
  out_dir <- dirname(output_file)
  ensure_output_dir(output_file)
  files_dir_name <- paste0(
    tools::file_path_sans_ext(basename(output_file)),
    "_files"
  )

  stage_dir <- tempfile("rmd-stage-", tmpdir = out_dir)
  dir.create(stage_dir, recursive = TRUE)
  on.exit(unlink(stage_dir, recursive = TRUE), add = TRUE)

  css_header <- create_css_header("files/article.css")
  on.exit(unlink(css_header), add = TRUE)
  mj <- mathjax_config()
  staged_output <- file.path(stage_dir, basename(output_file))

  # Disabling intermediates_generator skips rmarkdown's preview render that
  # emits deprecated --mathjax on Pandoc >= 3.11.
  format <- rmarkdown::html_document(
    css = NULL,
    theme = NULL,
    highlight = NULL,
    self_contained = FALSE,
    includes = rmarkdown::includes(in_header = css_header),
    mathjax = mj$mathjax,
    pandoc_args = mj$pandoc_args
  )
  format$intermediates_generator <- NULL

  rmarkdown::render(
    source_file,
    format,
    output_file = basename(staged_output),
    output_dir = stage_dir,
    intermediates_dir = stage_dir
  )

  staged_images_dir <- stage_images(stage_dir, files_dir_name)
  document <- xml2::read_html(staged_output) |>
    transform_rmd_dom(img_prefix, files_dir_name)
  validate_rmd_dom(document, img_prefix, staged_images_dir, files_dir_name)

  temp_html <- tempfile("rmd-out-", tmpdir = out_dir, fileext = ".html")
  committed <- FALSE
  on.exit(
    if (!committed && file.exists(temp_html)) unlink(temp_html),
    add = TRUE
  )
  xml2::write_html(document, temp_html)

  public_images <- file.path(out_dir, "images")
  unlink(public_images, recursive = TRUE)
  if (!file.rename(staged_images_dir, public_images) ||
        !file.rename(temp_html, output_file)) {
    stop("Could not commit rendered HTML and images", call. = FALSE)
  }
  committed <- TRUE
  TRUE
}

# Move a rendered PDF into its final destination, supporting cross-device
# paths.
move_rendered_file <- function(source_path, dest_path) {
  ensure_output_dir(dest_path)
  src_norm <- normalizePath(source_path, mustWork = FALSE)
  dst_norm <- normalizePath(dest_path, mustWork = FALSE)
  if (identical(src_norm, dst_norm)) {
    return(invisible(dest_path))
  }
  if (file.exists(dest_path)) {
    unlink(dest_path)
  }
  if (!file.rename(source_path, dest_path)) {
    if (!file.copy(source_path, dest_path, overwrite = TRUE)) {
      stop("Could not commit rendered PDF to ", dest_path, call. = FALSE)
    }
    unlink(source_path)
  }
  invisible(dest_path)
}

# Compile an R Markdown source file to PDF in the source directory, then move.
render_pdf <- function(source_file, output_file) {
  if (!requireNamespace("rmarkdown", quietly = TRUE)) {
    stop("rmarkdown is required for R Markdown rendering", call. = FALSE)
  }
  ensure_output_dir(output_file)
  source_dir <- dirname(source_file)
  temp_pdf <- tempfile("rmd-pdf-", tmpdir = source_dir, fileext = ".pdf")
  on.exit(if (file.exists(temp_pdf)) unlink(temp_pdf), add = TRUE)

  rendered_pdf <- rmarkdown::render(
    source_file,
    rmarkdown::pdf_document(
      toc = TRUE,
      toc_depth = 3,
      fig_crop = FALSE,
      includes = rmarkdown::includes(in_header = "files/preamble.tex")
    ),
    output_file = basename(temp_pdf)
  )
  move_rendered_file(rendered_pdf, output_file)
  TRUE
}

if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  if (length(args) != 2L) {
    stop("Usage: make.R <source.Rmd> <output.(html|pdf)>", call. = FALSE)
  }

  source_file <- args[[1]]
  output_file <- args[[2]]
  ensure_output_dir(output_file)

  if (endsWith(output_file, ".html")) {
    render_html(source_file, output_file)
  } else if (endsWith(output_file, ".pdf")) {
    render_pdf(source_file, output_file)
  } else {
    stop("ERROR: output must end with .html or .pdf", call. = FALSE)
  }
}
