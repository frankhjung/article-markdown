---
status: accepted
---

# REQ-003 Cheltenham Climate Article Review and Refinements

## Objective

Refine [cheltenham-climate/article.Rmd](../cheltenham-climate/article.Rmd)
following a factual, statistical, editorial, and R code audit against the raw
Bureau of Meteorology (BOM) dataset ([IDCJAC0010_086077_1800_Data.csv][bom-csv])
and bundled product metadata ([IDCJAC0010_086077_1800_Note.txt][bom-note]).

All core numbers in the article check out against the CSV (`20,430` total rows,
`470` blank rows, `19,960` valid daily readings, `0.21 °C/decade` full-record
anomaly slope, `0.44 °C/decade` 1972+ annual-maximum slope, `46.7 °C` peak on
7 February 2009, `6.6 °C` lowest maximum on 7 July 1973, and six calendar
months averaging above `29 °C`). This requirement resolves remaining statistical
overclaims, prose-to-data inconsistencies, stale hard-coded figures, hidden
helper references, and chart pacing.

## Decisions & Non-Goals

### Settled Architectural & Editorial Decisions

1. **Code visibility & helper organisation (`echo = TRUE`):**
   - Keep `echo = TRUE` across analysis chunks so readers see the reproducible R
     workflow inline.
   - Surface the two core statistical functions (`fit_temp_trend()` and
     `compute_daily_anomalies()`) inline where linear trends and anomalies are
     first introduced, using `knitr` chunk references (`ref.label` in `setup`
     with `eval = FALSE` on the display chunks) so opening lede statistics and
     visible code share one DRY definition.
   - Keep `ggplot2` styling (`theme_climate()`, `scale_temp_diverging()`,
     `geom_linear_trend()`, `temp_axis_label()`) and CSV/date utilities
     (`load_bom_data()`, `clean_climate_data()`, `aggregate_mean_count()`,
     `format_date_*()`) in hidden `setup`, and remove `"defined in setup"`
     references from prose.
   - Set explicit opaque white backgrounds (`plot.background` and
     `panel.background` via `element_rect(fill = "white", color = NA)`) inside
     `theme_climate()` so externalised PNGs (per
     [REQ-002](./REQ-002-externalising-rmarkdown-graphs.md)) render cleanly on
     dark browser themes.
2. **Chart & table pacing (balanced trim):**
   - **Add** a `year × month` **coverage heatmap** (observed fraction of days
     per month, `1971–2026`) in *Tidying Up 55 Years of Readings* alongside the
     quality-flag summary table so missing blocks (`1971`, `1992`, `1995`,
     `2026`) are visible at a glance.
   - **Drop** the sparse `> 29 °C` monthly bar chart (where 10 of 12 calendar
     months are zero), retaining the compact 6-row table and noting that four of
     the six extreme months occurred before 2001.
   - **Retain** the monthly boxplot, annual-maximum scatter (`1972–2026`),
     annual anomaly scatter, warming stripes, and seasonal facets with the
     seasonal regression table.
3. **Statistical invariants for incomplete & patchy years:**
   - **`annual_max` (`1972–2026`):** Exclude partial `1971` (`year >= 1972L`),
     which started on 4 August and missed peak January–February summer
     completely (`34.6 °C` vs a `40.5 °C` median annual peak). Report the
     `1972–2026` trend (`0.44 °C/decade`, 95% CI `0.04 to 0.84`) as primary and
     remove the unsupported claim that yearly peaks climb faster than anomalies
     (whose 95% CI `0.12 to 0.30` overlaps).
   - **`annual_anomaly` & warming stripes (`1971–2026`):** Retain all observed
     years (`0.21 °C/decade`, ~`1.1 °C` across the record) so the warming
     stripes have no missing-year holes; report the complete-year (`>= 350`
     observed days) sensitivity slope (`0.18 °C/decade`); and draw coolest
     (`1996, 1986, 1978`) and warmest (`2007, 2025, 2014`) prose callouts from
     complete (`>= 350`-day) years.
4. **Inverted-pyramid lede:**
   - **Paragraph 1:** Lead immediately with the empirical finding (`0.21 °C` per
     decade, roughly `1.1 °C` across the record, upward slopes across all four
     seasons—clearest in winter and spring).
   - **Paragraph 2:** Follow with the October 2021 personal origin story and
     amateur-analysis disclaimer.

### Explicit Non-Goals

- Switching to `echo = FALSE` or cutting the article down to a three-figure,
  zero-table summary.
- Replacing ASCII hyphens (`1971-2026`) with Unicode en-dashes inside `ggplot2`
  `labs()` titles and subtitles (`grDevices::pdf` emits `mbcsToSbcs` warnings on
  Unicode en-dashes during PDF builds; en-dashes remain in Markdown prose only).
- Adding `self_contained: false` in `article.Rmd` YAML, setting
  `fig.path = "images/"` (which writes generated files into Git-tracked
  `images/`), or adding side-effecting `ggsave()` wrappers—external image
  rendering is governed entirely by
  [REQ-002](./REQ-002-externalising-rmarkdown-graphs.md).
- Cropping or resizing [banner.jpg][banner-img] (`1600×779`).

## Required Changes in `cheltenham-climate/article.Rmd`

### 1. Factual & Statistical Accuracy Fixes

1. **Lede trend wording:** State that daytime highs have risen by roughly
   `0.21 °C` per decade—about `1.1 °C` across the fitted record (not a raw
   comparison of two periods)—and drop the claim that single-day annual peaks
   climb faster than mean anomalies.
2. **Consistent 1971 gap description:** State consistently that `1971` missed
   January–July plus 1–3 August (recording began on `1971-08-04`, leaving `150`
   valid days), removing the contradictory claim that `1971` only *"missed
   January and February"*.
3. **Complete accounting of `< 350`-day years:** Account accurately for all six
   years with fewer than `350` valid readings (`1971`: 150, `1992`: 280,
   `1993`: 342, `1994`: 343, `1995`: 325, `2026`: 338) rather than implying only
   `1971`, `1992`, `1995`, and `2026` crossed that threshold.
4. **Dynamic inline gap & date calculations:** Compute missing-day counts for
   `1992` (`86` missing days) and `1995` (`40` missing days), end-of-record
   dates (replacing hard-coded `"7 December"`), and decade labels dynamically in
   R so prose cannot drift if the CSV is refreshed.
5. **1995 gap characterisation:** Describe `1995` accurately as scattered gaps
   (`25` missing days in May, `9` in March, plus single days) rather than a
   *"missing month"* alongside `1971` and `1992`.
6. **BOM `Quality = N` definition & span:** Cite the definition in
   [IDCJAC0010_086077_1800_Note.txt][bom-note]: rows where quality control is
   not yet complete (no significant errors detected so far) or the exact
   observation date is uncertain. Compute the count (`1,129` rows, `5.7%`) and
   year range (`2014–2026`) dynamically rather than calling them only *"recent
   rows"*.
7. **Sourced caveats & ACORN-SAT:** Attribute automatic weather station (AWS)
   and short site-move remarks accurately to BOM's general product notes in
   [IDCJAC0010_086077_1800_Note.txt][bom-note], phrase urban growth around
   Moorabbin Airport as a general local caveat rather than claiming station
   notes state it, and retain the explicit caveat that Station `086077` is
   outside BOM's homogenised ACORN-SAT network.
8. **Seasonal multiple-testing nuance:** Note that all four seasonal slopes are
   positive, with winter (`+0.25 °C/decade`, *p* = `0.000105`) and spring
   (`+0.32 °C/decade`, *p* = `0.00127`) remaining clear even after correcting
   for four seasonal tests, while summer (*p* = `0.0449`, $R^2$ = `0.074`) and
   autumn (*p* = `0.0312`, $R^2$ = `0.086`) are noisier.
9. **Complete-year anomaly callouts:** Compute coolest (`1996, 1986, 1978`) and
   warmest (`2007, 2025, 2014`) years from complete years (`>= 350` observed
   days) so patchy `1992`/`1995` and partial `2026` do not distort extreme-year
   rankings, and report the complete-year anomaly slope (`0.18 °C/decade`)
   alongside the full-record slope (`0.21 °C/decade`).
10. **Post-2005 warming stripes & citation:** Replace *"a wall of warm reds
    after 2005"* with *"mostly warm reds after 2005"* (18 of 21 years from
    2006–2026 sit above baseline, with `2011`, `2020`, and `2021` slightly
    cooler), and link Ed Hawkins's
    [Show Your Stripes](https://showyourstripes.info/) project.
11. **Accurate $R^2$ interpretation:** Replace *"Year-to-year weather swings
    explain most of the scatter ($R^2$ = ...)"* with *"A linear time trend
    explains only about X% of the year-to-year variation ($R^2$ = ...)"*.

### 2. Consistency, Formatting & Editorial Polish

- **Station number formatting:** Format the preview table's `Station` column
  with a leading zero (`sprintf("%06d", ...)` → `086077`) so table output
  matches prose and chart captions.
- **Cheltenham vs Moorabbin Airport:** Clarify in the lede and *Where the
  Numbers Come From* that Moorabbin Airport (`086077`) is the BOM weather
  station immediately adjacent to Cheltenham.
- **BOM reference links:** Replace the generic Melbourne forecast link with
  BOM's [Station 086077 climate summary][bom-station] and
  [Climate Data Online][bom-cdo], keeping the daily archive link.
- **Descriptive banner alt text:** Update line 8 alt text for
  [banner.jpg][banner-img] to describe the artwork explicitly:

  ```markdown
  ![Coloured-pencil illustration of a Stevenson screen, windsock, and light aircraft taking off over warming-striped runway grass at Moorabbin Airport](images/banner.jpg)
  ```

- **Editorial tightening:**
  - Tighten transitional phrasing (*"Weather records are rarely spotless. Next,
    I drop blank readings and map where the gaps sit."*).
  - Tighten the conclusion (*"Even with those caveats—and across just 55
    years—my October 2021 question got a plain answer: about 0.2 °C per decade
    at this station, upward in every season and clearest in winter and
    spring."*).

### 3. R Code Structure (`gnur-programmer`)

- **Opaque white plot background in `theme_climate()`:**

  ```r
  plot.background = element_rect(fill = "white", color = NA),
  panel.background = element_rect(fill = "white", color = NA),
  ```

- **DRY inline statistical helpers via `knitr` `ref.label`:**
  - Place `fit_temp_trend()` in a named chunk `{r fit-helper, eval=FALSE}` in
    *Chasing the Hottest Day of Each Year* and `compute_daily_anomalies()` in
    `{r anomaly-helper, eval=FALSE}` in *Cutting Through the Noise: Anomalies
    and Warming Stripes*.
  - Execute both chunks inside `setup` before `lede` is computed so definitions
    exist once with zero duplication.
- **Coverage heatmap chunk (`{r coverage-heatmap}`):**
  - Compute exact calendar days per `(year, month)` across `1971–2026` (handling
    leap years purely in base R), merge with observed valid counts (`0` for
    unobserved months), and plot `year` vs `month` with `geom_tile()` shaded by
    percentage of days observed (`0%`–`100%`).

## Verification Plan

1. **Static & style checks:**
   - Verify 0 prose/comment lines exceed 80 columns in
     [cheltenham-climate/article.Rmd](../cheltenham-climate/article.Rmd).
   - Run `Rscript -e "print(lintr::lint('cheltenham-climate/article.Rmd'))"` and
     confirm `No lints found.`.
2. **Build & statistical verification:**
   - Run `make -B cheltenham-climate` and confirm clean HTML compilation with 0
     R warnings or errors.
   - Confirm all 6 rendered charts (`coverage-heatmap`, `monthly-boxplot`,
     `trend-plot`, `anomaly-trend-plot`, `warming-stripes`, `seasonal-trends`)
     have opaque white backgrounds and accurate titles/captions.
   - Render PDF via `rmarkdown::pdf_document` to confirm 0 `mbcsToSbcs` Unicode
     warnings.

[bom-csv]:
../cheltenham-climate/files/IDCJAC0010_086077_1800_Data.csv
[bom-note]:
../cheltenham-climate/files/IDCJAC0010_086077_1800_Note.txt
[banner-img]:
../cheltenham-climate/images/banner.jpg
[bom-station]:
http://www.bom.gov.au/climate/averages/tables/cw_086077_Info.shtml
[bom-cdo]:
http://www.bom.gov.au/climate/data/
