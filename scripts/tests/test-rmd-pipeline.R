# Offline unit tests for the R Markdown transform pipeline.

pipeline <- new.env(parent = globalenv())
source("files/make.R", local = pipeline)

assert_true <- function(condition, message) {
  if (!isTRUE(condition)) stop("FAIL: ", message, call. = FALSE)
}

assert_error <- function(expression, pattern, message) {
  caught <- tryCatch({
    force(expression)
    NULL
  }, error = function(err) conditionMessage(err))
  if (is.null(caught)) stop("FAIL: ", message, " (no error)", call. = FALSE)
  if (!grepl(pattern, caught, fixed = FALSE)) {
    stop("FAIL: ", message, " (got: ", caught, ")", call. = FALSE)
  }
}

test_image_url_prefix <- function() {
  assert_true(
    identical(pipeline$image_url_prefix(""), "images/"),
    "empty IMAGE_BASE_URL should return images/"
  )
  assert_true(
    identical(
      pipeline$image_url_prefix("https://assets.example.com/blog/"),
      "https://assets.example.com/blog/images/"
    ),
    "trailing slash in IMAGE_BASE_URL should be stripped"
  )
  bad <- list(
    c("http://assets.example.com", "https://"),
    c("https://", "https://"),
    c("https://assets.example.com/a ../b", "whitespace"),
    c("https://assets.example.com/a?b", "whitespace"),
    c("https://assets.example.com/a#b", "whitespace"),
    c("https://assets.example.com/a/../b", "unsafe")
  )
  for (item in bad) {
    assert_error(
      pipeline$image_url_prefix(item[[1]]), item[[2]],
      paste("reject", item[[1]])
    )
  }
  cat("PASS: IMAGE_BASE_URL validation\n")
}

test_dom_transforms <- function() {
  doc <- xml2::read_html(paste0(
    "<html><head><script src='https://cdn.example.com/header-attrs.js'>",
    "</script></head><body><h1 class='title'>T</h1>",
    "<h2 class='subtitle'>S</h2><h3 class='author'>A</h3>",
    "<h4 class='date'>D</h4><p><img src='images/banner.png'></p>",
    "<p><img src='report.v1_files/figure-html/chart.png'></p>",
    "<p><img src='https://example.com/ext.png'></p>",
    "<pre><code><img src='images/code.png'></code></pre>",
    "<p><img src='../images/x.png'><img src='http://e/images/y.png'></p>",
    "</body></html>"
  ))
  doc <- pipeline$transform_rmd_dom(
    doc, "https://assets.example.com/images/", "report.v1_files"
  )
  hdrs <- xml2::xml_find_all(doc, ".//body/header[@id='title-block-header']")
  assert_true(length(hdrs) == 1L, "title header wrapped")
  assert_true(length(xml2::xml_children(hdrs[[1]])) == 4L, "4 header items")
  assert_true(
    length(xml2::xml_find_all(doc, ".//script")) == 0L,
    "header-attrs.js removed"
  )
  srcs <- xml2::xml_attr(xml2::xml_find_all(doc, ".//img"), "src")
  expected <- c(
    "https://assets.example.com/images/banner.png",
    "https://assets.example.com/images/chart.png",
    "https://example.com/ext.png",
    "images/code.png",
    "../images/x.png",
    "http://e/images/y.png"
  )
  assert_true(identical(srcs, expected), "expected rewritten/preserved srcs")

  pipeline$transform_rmd_dom(
    doc, "https://assets.example.com/images/", "report.v1_files"
  )
  assert_true(
    length(xml2::xml_find_all(
      doc, ".//body/header[@id='title-block-header']"
    )) == 1L,
    "wrap_title_header is idempotent"
  )
  cat("PASS: DOM transforms\n")
}

test_validation_and_collisions <- function() {
  work_dir <- tempfile("rmd-val-")
  stage_dir <- file.path(work_dir, "stage")
  img_dir <- file.path(stage_dir, "images")
  dir.create(img_dir, recursive = TRUE)
  on.exit(unlink(work_dir, recursive = TRUE), add = TRUE)
  writeLines("b", file.path(img_dir, "banner.png"))

  hdr <- "<header id='title-block-header'><h1 class='title'>T</h1></header>"
  valid <- xml2::read_html(paste0(
    "<html><body>", hdr,
    "<img src='https://assets.example.com/images/banner.png'>",
    "<img src='https://example.com/ext.png'></body></html>"
  ))
  assert_true(
    pipeline$validate_rmd_dom(
      valid, "https://assets.example.com/images/", img_dir, "custom_files"
    ),
    "valid DOM passes"
  )

  bad <- list(
    c("<h1 class='title'>T</h1>", "title-block", "images/"),
    c(paste0(hdr, "<script src='https://c/header-attrs.js'></script>"),
      "header-attrs\\.js", "images/"),
    c(paste0(hdr, "<img>"), "non-empty src", "images/"),
    c(paste0(hdr, "<img src=''>"), "non-empty src", "images/"),
    c(paste0(hdr, "<img src='/images/banner.png'>"), "unrewritten", "images/"),
    c(paste0(hdr, "<img src='../images/banner.png'>"),
      "unrewritten", "images/"),
    c(paste0(hdr, "<img src='article_files/figure-html/a.png'>"),
      "unrewritten", "images/"),
    c(paste0(hdr, "<img src='custom_files/figure-html/a.png'>"),
      "unrewritten", "images/"),
    c(paste0(hdr, "<img src='images/missing.png'>"), "missing", "images/"),
    c(paste0(hdr, "<img src='https://a.com/images/missing.png'>"),
      "missing", "https://a.com/images/")
  )
  for (item in bad) {
    doc <- xml2::read_html(paste0("<html><body>", item[[1]], "</body></html>"))
    assert_error(
      pipeline$validate_rmd_dom(doc, item[[3]], img_dir, "custom_files"),
      item[[2]],
      paste("reject", item[[1]])
    )
  }

  old_wd <- setwd(work_dir)
  on.exit(setwd(old_wd), add = TRUE)
  dir.create("images")
  writeLines("s", "images/same.png")
  fig_dir <- file.path(stage_dir, "article_files", "figure-html")
  dir.create(fig_dir, recursive = TRUE)
  writeLines("p", file.path(fig_dir, "same.png"))
  assert_error(
    pipeline$stage_images(stage_dir, "article_files"),
    "collision",
    "filename collision aborts"
  )
  cat("PASS: validation gate and image collisions\n")
}

test_offline_payload_roundtrip <- function() {
  rt_dir <- tempfile("rmd-rt-")
  img_dir <- file.path(rt_dir, "images")
  dir.create(img_dir, recursive = TRUE)
  on.exit(unlink(rt_dir, recursive = TRUE), add = TRUE)
  writeLines("b", file.path(img_dir, "banner.png"))

  doc <- xml2::read_html(paste0(
    "<!DOCTYPE html><html><head><style>body{color:#333;}</style>",
    "<script src='https://c/header-attrs.js'></script></head><body>",
    "<h1 class='title'>Sample</h1><p><img src='images/banner.png'></p>",
    "<script>s.src='https://mathjax.rstudio.com/latest/MathJax.js';</script>",
    "</body></html>"
  ))
  doc <- pipeline$transform_rmd_dom(
    doc, "https://assets.example.com/images/", "article_files"
  )
  assert_true(
    pipeline$validate_rmd_dom(
      doc, "https://assets.example.com/images/", img_dir, "article_files"
    ),
    "round-trip DOM valid"
  )

  html_file <- file.path(rt_dir, "article.html")
  payload_file <- file.path(rt_dir, "payload.html")
  xml2::write_html(doc, html_file)
  cmd <- sprintf(
    "source scripts/blogger/payload.sh && %s && %s",
    sprintf(
      "blogger_payload_extract_post_payload %s %s",
      shQuote(html_file), shQuote(payload_file)
    ),
    sprintf(
      "blogger_payload_validate_post_payload %s false 1000000",
      shQuote(payload_file)
    )
  )
  assert_true(identical(system2("bash", c("-c", shQuote(cmd))), 0L),
              "payload.sh accepts xml2 HTML")
  text <- paste(readLines(payload_file, warn = FALSE), collapse = "\n")
  assert_true(!grepl("title-block-header|<style", text), "wrappers stripped")
  assert_true(
    grepl("MathJax.js", text, fixed = TRUE) &&
      grepl("https://assets.example.com/images/banner.png", text, fixed = TRUE),
    "MathJax and HTTPS image URL preserved"
  )
  cat("PASS: offline xml2 to payload.sh round-trip\n")
}

test_move_rendered_file <- function() {
  work_dir <- tempfile("rmd-pdf-move-")
  dir.create(work_dir, recursive = TRUE)
  on.exit(unlink(work_dir, recursive = TRUE), add = TRUE)

  src <- file.path(work_dir, "temp.pdf")
  dst <- file.path(work_dir, "public", "article.pdf")
  writeLines("pdf-v1", src)
  pipeline$move_rendered_file(src, dst)
  assert_true(
    !file.exists(src) && file.exists(dst) &&
      identical(readLines(dst, warn = FALSE), "pdf-v1"),
    "move_rendered_file creates target dir and moves PDF"
  )

  src2 <- file.path(work_dir, "temp2.pdf")
  writeLines("pdf-v2", src2)
  pipeline$move_rendered_file(src2, dst)
  assert_true(
    !file.exists(src2) &&
      identical(readLines(dst, warn = FALSE), "pdf-v2"),
    "move_rendered_file overwrites existing PDF"
  )

  pipeline$move_rendered_file(dst, dst)
  assert_true(
    file.exists(dst) &&
      identical(readLines(dst, warn = FALSE), "pdf-v2"),
    "move_rendered_file is a no-op for identical paths"
  )
  cat("PASS: PDF move helper\n")
}

test_image_url_prefix()
test_dom_transforms()
test_validation_and_collisions()
test_offline_payload_roundtrip()
test_move_rendered_file()
