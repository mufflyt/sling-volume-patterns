# Written before R/18c_plain_figures.R. A reader who sees only a figure must
# be able to tell what every number counts.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)
input_path <- function(file_name) {
  testthat::test_path("..", "..", "inputs", file_name)
}
read_input <- function(file_name) {
  readr::read_csv(input_path(file_name), show_col_types = FALSE)
}
cohort_table <- read_input("cohort_table_dec27.csv")
biller_totals <- read_input("biller_totals_dec27.csv")
yearly_volume <- read_annual_specialty_volume(
  input_path("annual_specialty_volume_dec27.csv"), FALSE
)

testthat::test_that("Hall of Shame: no number in the flow chart is bare", {
  # 83,102 (59.7%) stood alone, so a reader could not tell what it counted
  boxes <- build_plain_flow(cohort_table, biller_totals, FALSE)
  box_lines <- unlist(strsplit(c(boxes$big_text, boxes$small_text), "\n"))
  with_number <- box_lines[grepl("[0-9]", box_lines)]
  names_unit <- grepl("surgeries|surgeons|clinicians|centers|claims", with_number)
  share_only <- grepl("^[0-9.]+%$", with_number)
  testthat::expect_true(all(names_unit | share_only))
  group_boxes <- dplyr::filter(boxes, part == "group")
  testthat::expect_true(all(grepl("of the sling surgeries",
                                  group_boxes$small_text)))
  testthat::expect_true(any(grepl("83,102 surgeries", group_boxes$small_text)))
  testthat::expect_true(any(grepl("630 surgeons", group_boxes$small_text)))
})

testthat::test_that("the flow chart keeps every published number", {
  boxes <- build_plain_flow(cohort_table, biller_totals, FALSE)
  all_text <- paste(boxes$big_text, boxes$small_text, collapse = " ")
  purrr::walk(c("161,592", "7,386", "14,910", "128", "240", "1,507",
                "139,296", "83,102", "13,292", "21,833", "20,103", "966",
                "59.7%", "9.5%", "15.7%", "14.4%", "0.7%"),
              function(known) {
                testthat::expect_true(grepl(known, all_text, fixed = TRUE),
                                      info = known)
              })
})

testthat::test_that("totals that disagree stop the flow chart", {
  wrong_totals <- dplyr::mutate(biller_totals, n_services = n_services + 1)
  testthat::expect_error(build_plain_flow(cohort_table, wrong_totals, FALSE),
                         "disagree")
})

testthat::test_that("the headlines are worked out from the data", {
  headline <- describe_plain_change(yearly_volume, FALSE)
  testthat::expect_equal(round(headline$fall_pct, 1), 20.0)
  testthat::expect_equal(headline$first_total, 14939)
  testthat::expect_equal(headline$last_total, 11945)
  testthat::expect_equal(round(headline$urology_part_pct, 1), 98.3)
  testthat::expect_equal(round(headline$first_share, 1), 58.6)
  testthat::expect_equal(round(headline$last_share, 1), 75.0)
  testthat::expect_equal(round(headline$all_years_share, 1), 69.2)
})

testthat::test_that("a headline the data no longer support stops the run", {
  flat_volume <- dplyr::mutate(
    yearly_volume,
    n_services = ifelse(year == 2023,
                        n_services[match(paste(2013, specialty),
                                         paste(year, specialty))], n_services)
  )
  testthat::expect_error(describe_plain_change(flat_volume, FALSE), "headline")
})

testthat::test_that("left out boxes say claims, never bills", {
  # one operation can bring claims from a surgeon and from a surgery center
  boxes <- build_plain_flow(cohort_table, biller_totals, FALSE)
  box_words <- paste(unlist(boxes), collapse = " ")
  testthat::expect_false(stringr::str_detect(box_words, "\\bbills?\\b"))
  testthat::expect_true(stringr::str_detect(box_words, "claims left out"))
})

testthat::test_that("the combined figure's percents belong to its bars", {
  bar_shares <- build_bar_shares(yearly_volume)
  testthat::expect_equal(sort(unique(bar_shares$year)), c(2013, 2023))
  year_sums <- dplyr::summarise(bar_shares, share = sum(share_pct),
                                .by = "year")
  testthat::expect_equal(year_sums$share, c(100, 100))
  urogynecologists <- bar_shares |>
    dplyr::filter(stringr::str_detect(.data$surgeon_group, "Urogyn")) |>
    dplyr::summarise(share = sum(share_pct), .by = "year") |>
    dplyr::arrange(.data$year)
  testthat::expect_equal(round(urogynecologists$share, 1), c(58.6, 75.0))
  combined <- plot_plain_combined(yearly_volume, FALSE)
  testthat::expect_match(combined$patches$annotation$title, "59%.*75%")
})

testthat::test_that("each figure says what it counts and drops the jargon", {
  purrr::walk(c("patchwork", "ragg"), testthat::skip_if_not_installed)
  volume_plot <- plot_plain_volume(yearly_volume, FALSE)
  shift_plot <- plot_plain_shift(yearly_volume, FALSE)
  flow_plot <- plot_plain_flow(cohort_table, biller_totals, FALSE)
  testthat::expect_s3_class(flow_plot, "ggplot")
  shown_text <- c(
    unlist(volume_plot$labels[c("title", "subtitle", "caption")]),
    unlist(flow_plot$labels[c("title", "subtitle", "caption")]),
    shift_plot$patches$annotation$title, shift_plot$patches$annotation$subtitle,
    shift_plot$patches$annotation$caption
  )
  testthat::expect_true(all(nchar(shown_text) > 0))
  testthat::expect_false(any(grepl("57288|cohort|physician-year|observed",
                                   shown_text, ignore.case = TRUE)))
  # every figure must warn that Medicare hides low-volume surgeons
  hides <- grepl("fewer than 11", shown_text)
  testthat::expect_gte(sum(hides), 3)
})

testthat::test_that("Hall of Shame: the axis says what is counted", {
  # "Observed sling services" told a reader nothing
  volume_plot <- plot_plain_volume(yearly_volume, FALSE)
  axis_name <- volume_plot$scales$get_scales("y")$name
  testthat::expect_match(axis_name, "Sling surgeries")
  testthat::expect_match(axis_name, "Medicare")
  testthat::expect_match(axis_name, "each year")
})

testthat::test_that("Hall of Shame: no dashed or unnamed line in Figure 3", {
  # the dashed line "All urogynecologists" confused readers
  share_panel <- plot_plain_lines(yearly_volume, "share", "A", "Percent of",
                                  80, "%.0f%%")
  drawn_lines <- ggplot2::layer_data(share_panel, 1)
  testthat::expect_equal(dplyr::n_distinct(drawn_lines$group), 4)
  testthat::expect_true(all(drawn_lines$linetype == 1))
  shift_plot <- plot_plain_shift(yearly_volume, FALSE)
  axis_names <- purrr::map_chr(1:2, function(panel) {
    shift_plot[[panel]]$scales$get_scales("y")$name
  })
  testthat::expect_false(any(stringr::str_detect(axis_names, "bserved")))
  testthat::expect_true(all(stringr::str_detect(axis_names, "Medicare\\ssling")))
})

testthat::test_that("groups are named beside their color, not in a legend", {
  volume_plot <- plot_plain_volume(yearly_volume, FALSE)
  testthat::expect_equal(volume_plot$theme$legend.position, "none")
  end_labels <- place_group_labels(yearly_volume, "stack")
  testthat::expect_equal(nrow(end_labels), 4)
  testthat::expect_true(all(diff(sort(end_labels$label_height)) > 0))
  line_labels <- place_group_labels(yearly_volume, "share")
  # names that sit on top of each other can't be read
  testthat::expect_true(all(diff(sort(line_labels$label_height)) >= 6.9))
})

testthat::test_that("Hall of Shame: no note says general surgeons", {
  # general surgery is another specialty
  testthat::expect_false(any(stringr::str_detect(
    stringr::str_to_lower(plain_notes), "general surgeon")))
})

testthat::test_that("each figure says what a sling and Medicare are", {
  captions <- c(
    plot_plain_flow(cohort_table, biller_totals, FALSE)$labels$caption,
    plot_plain_volume(yearly_volume, FALSE)$labels$caption,
    plot_plain_shift(yearly_volume, FALSE)$patches$annotation$caption
  )
  testthat::expect_length(captions, 3)
  testthat::expect_true(all(stringr::str_detect(captions, "A sling treats")))
  testthat::expect_true(all(stringr::str_detect(captions, "Medicare is")))
  testthat::expect_true(all(stringr::str_detect(captions,
                                                "obstetrician-gynecologist")))
  testthat::expect_true(all(stringr::str_detect(captions, "fewer than 11")))
})

testthat::test_that("a headline fits a glance", {
  headlines <- c(
    plot_plain_volume(yearly_volume, FALSE)$labels$title,
    plot_plain_flow(cohort_table, biller_totals, FALSE)$labels$title,
    plot_plain_shift(yearly_volume, FALSE)$patches$annotation$title
  )
  testthat::expect_true(all(stringr::str_count(headlines, "\\S+") <= 13))
})

testthat::test_that("the titles can be left off for the journal", {
  no_title <- plot_plain_volume(yearly_volume, FALSE, show_title = FALSE)
  testthat::expect_null(no_title$labels$title)
})

testthat::test_that("the run writes three figures as PNG and PDF", {
  purrr::walk(c("patchwork", "ragg"), testthat::skip_if_not_installed)
  figure_folder <- file.path(tempdir(), "plain_figures")
  figure_paths <- make_plain_figures(
    input_folder = testthat::test_path("..", "..", "inputs"),
    figure_folder = figure_folder, show_title = TRUE, verbose = FALSE
  )
  testthat::expect_length(figure_paths, 4)
  testthat::expect_true(all(file.exists(figure_paths)))
  testthat::expect_true(all(file.size(figure_paths) > 5000))
  testthat::expect_error(make_plain_figures(verbose = "yes"))
})
