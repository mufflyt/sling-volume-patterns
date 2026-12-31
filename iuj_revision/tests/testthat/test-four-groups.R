# Written before R/19_four_groups.R. Physicians in the toy tables are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)
input_path <- function(file_name) {
  testthat::test_path("..", "..", "inputs", file_name)
}
read_input <- function(file_name) {
  readr::read_csv(input_path(file_name), show_col_types = FALSE)
}
saved_groups <- read_input("followup_groups_dec27.csv")
saved_ratios <- read_input("followup_ratios_dec27.csv")
saved_generalists <- read_input("generalists_by_board_dec27.csv")

testthat::test_that("saved ratios give back whole counts that add up", {
  counts <- recover_followup_counts(saved_groups, saved_ratios,
                                    saved_generalists, 253, FALSE)
  testthat::expect_equal(counts$surgeon_group, four_group_names)
  testthat::expect_equal(sum(counts$n_physicians), 842)
  testthat::expect_equal(sum(counts$n_visible), 253 + 78)
  testthat::expect_equal(sum(counts$n_visible[1:2]), 253)
  testthat::expect_true(all(counts$n_visible == round(counts$n_visible)))
})

testthat::test_that("Hall of Shame: a ratio that gives no whole count stops", {
  bent_ratios <- dplyr::mutate(
    saved_ratios, risk_ratio = ifelse(.data$comparison == "Trained in urology",
                                      .data$risk_ratio * 1.004,
                                      .data$risk_ratio)
  )
  testthat::expect_error(
    recover_followup_counts(saved_groups, bent_ratios, saved_generalists, 253,
                            FALSE), "whole"
  )
  testthat::expect_error(
    recover_followup_counts(saved_groups, saved_ratios, saved_generalists, 250,
                            FALSE), "add up"
  )
})

testthat::test_that("Hall of Shame: counts under 11 never get out", {
  testthat::expect_error(
    recover_followup_counts(
      saved_groups, saved_ratios,
      dplyr::mutate(saved_generalists, n_slings_visible_again = c(39, 10)),
      253, FALSE
    )
  )
})

testthat::test_that("the change from first to last year uses the right rows", {
  yearly <- read_annual_specialty_volume(
    input_path("annual_specialty_volume_dec27.csv"), FALSE
  )
  change <- summarise_group_change(yearly, 2013, 2023, FALSE)
  testthat::expect_equal(change$surgeon_group[1:4], four_group_names)
  urology <- dplyr::filter(change, surgeon_group == "General urologists")
  testthat::expect_equal(urology$services_first, 3563)
  testthat::expect_equal(urology$services_last, 1067)
  testthat::expect_equal(round(urology$pct_change_services, 1), -70.1)
  testthat::expect_equal(sum(change$services_first), 14939)
  testthat::expect_equal(round(sum(change$share_last), 6), 100)
})

testthat::test_that("the two boards are compared as independent samples", {
  same <- compare_board_ratios(tibble::tibble(
    comparison = c("Trained in OB/GYN", "Trained in urology"),
    model = "Baseline volume", risk_ratio = 2, conf_low = 1.5,
    conf_high = 2^2 / 1.5
  ), "Baseline volume", FALSE)
  testthat::expect_equal(same$ratio_of_ratios, 1)
  testthat::expect_equal(same$p_value, 1)
  apart <- compare_board_ratios(tibble::tibble(
    comparison = c("Trained in OB/GYN", "Trained in urology"),
    model = "Baseline volume", risk_ratio = c(1, 4), conf_low = c(0.9, 3.6),
    conf_high = c(1 / 0.9, 16 / 3.6)
  ), "Baseline volume", FALSE)
  testthat::expect_lt(apart$p_value, 0.001)
  testthat::expect_equal(apart$ratio_of_ratios, 4)
})

testthat::test_that("group limits contain the observed share and add up", {
  yearly <- read_annual_specialty_volume(
    input_path("annual_specialty_volume_dec27.csv"), FALSE
  )
  limits <- bound_group_shares(
    yearly, read_input("national_cpt57288_geography_service.csv"), FALSE
  )
  testthat::expect_true(all(limits$lowest_pct < limits$highest_pct))
  gap <- dplyr::filter(limits, year == 2013)
  # every group gets the same unobserved services added
  testthat::expect_equal(diff(range(gap$highest_pct - gap$lowest_pct)), 0)
  both <- bound_urps_share(
    yearly, read_input("national_cpt57288_geography_service.csv"),
    verbose = FALSE
  )
  testthat::expect_equal(
    sum(gap$lowest_pct[gap$surgeon_group %in% four_group_names[1:2]]),
    both$urps_share_lower[both$year == 2013]
  )
})

make_followed <- function(n_each = 1500, seed = 57288) {
  set.seed(seed)
  tibble::tibble(
    Rndrng_NPI = as.character(seq_len(4 * n_each)),
    is_urogynecologist = rep(c(TRUE, TRUE, FALSE, FALSE), each = n_each),
    training = rep(c("OB/GYN", "Urology", "Urology", "OB/GYN"), each = n_each),
    baseline_volume = 11 + stats::rpois(4 * n_each, 7),
    baseline_years_seen = 1L + stats::rbinom(4 * n_each, 1, 0.6),
    kept_visible = stats::runif(4 * n_each) <
      rep(c(0.6, 0.4, 0.15, 0.25), each = n_each)
  )
}

testthat::test_that("four groups are named by certification and board", {
  followed <- add_four_groups(make_followed(20))
  testthat::expect_equal(
    unique(as.character(followed$surgeon_group)), four_group_names
  )
})

testthat::test_that("splitting never exposes what the pooled table allows", {
  # pooled counts by band are already public, so hiding one board is not enough
  few <- make_followed(60) |>
    dplyr::filter(!(training == "Urology" & is_urogynecologist &
                      baseline_volume >= 20 & kept_visible) |
                    dplyr::row_number() %% 9 == 0)
  bands <- split_followup_counts(add_four_groups(few), "volume_band")
  hidden_rows <- dplyr::filter(bands, n_visible %in% c("<11", "hidden"))
  testthat::expect_gt(nrow(hidden_rows), 0)
  boards_hidden <- dplyr::count(hidden_rows, certification, split_value)
  testthat::expect_true(all(boards_hidden$n == 2))
  bands_hidden <- dplyr::count(boards_hidden, certification)
  testthat::expect_true(all(bands_hidden$n >= 2))
  shown <- suppressWarnings(as.numeric(c(bands$n_visible, bands$n_not_visible)))
  testthat::expect_true(all(is.na(shown) | shown == 0 | shown >= 11))
})

testthat::test_that("large groups are shown and add up", {
  followed <- add_four_groups(make_followed())
  years <- split_followup_counts(followed, "years_seen")
  testthat::expect_equal(sum(as.numeric(years$n_physicians)), 6000)
  testthat::expect_equal(sum(as.numeric(years$n_visible)),
                         sum(followed$kept_visible))
})

testthat::test_that("the four-group model recovers known ratios", {
  ratios <- fit_four_groups(add_four_groups(make_followed(6000)), 0.95, FALSE)
  adjusted <- dplyr::filter(ratios, model == "Baseline volume",
                            physicians == "Everyone")
  testthat::expect_equal(adjusted$surgeon_group, four_group_names[-1])
  expected <- c(0.4, 0.15, 0.25) / 0.6
  testthat::expect_true(all(abs(adjusted$risk_ratio - expected) < 0.05))
})

testthat::test_that("a group with too few outcomes gets no estimate", {
  small <- add_four_groups(make_followed(30))
  ratios <- fit_four_groups(small, 0.95, FALSE)
  testthat::expect_true(all(is.na(ratios$risk_ratio) |
                              ratios$n_outcomes_smallest_group >= 10))
  testthat::expect_true(any(ratios$note == "Too few outcomes"))
})

testthat::test_that("known counts by group stop a changed run", {
  followed <- add_four_groups(make_followed(100))
  right <- as.integer(table(followed$surgeon_group[followed$kept_visible]))
  testthat::expect_silent(check_four_group_counts(followed, right, FALSE))
  testthat::expect_error(check_four_group_counts(followed, right + 1L, FALSE),
                         "Stop")
})

testthat::test_that("the figures draw all four groups", {
  purrr::walk(c("patchwork", "ragg", "forcats"),
              testthat::skip_if_not_installed)
  yearly <- read_annual_specialty_volume(
    input_path("annual_specialty_volume_dec27.csv"), FALSE
  )
  shift <- plot_four_group_shift(yearly, FALSE)
  testthat::expect_s3_class(shift, "patchwork")
  counts <- recover_followup_counts(saved_groups, saved_ratios,
                                    saved_generalists, 253, FALSE)
  dots <- build_four_group_dots(counts, verbose = FALSE)
  testthat::expect_equal(nrow(dots), 842)
  testthat::expect_equal(sum(dots$observed_again), 331)
  testthat::expect_s3_class(plot_four_group_dots(counts, FALSE), "ggplot")
})

testthat::test_that("the extra figures keep one color and name per group", {
  purrr::walk(c("patchwork", "ragg", "forcats"),
              testthat::skip_if_not_installed)
  yearly <- read_annual_specialty_volume(
    input_path("annual_specialty_volume_with_2024.csv"), FALSE
  )
  national <- readr::read_csv(
    testthat::test_path("..", "..", "tables",
                        "table_s1_ascertainment_by_year.csv"),
    show_col_types = FALSE
  )
  parts <- build_four_group_iceberg(yearly, national, FALSE)
  first_year <- dplyr::filter(parts, year == 2013)
  testthat::expect_equal(sum(first_year$n_services), 37248)
  testthat::expect_equal(max(first_year$high), 14939)
  testthat::expect_setequal(unique(parts$part),
                            c(four_group_names, "Not observed"))
  testthat::expect_s3_class(plot_four_group_path(yearly, FALSE), "ggplot")
  # the paper's volume figure already used these colors and names
  testthat::expect_equal(unname(clinical_colors), unname(four_group_colors))
  testthat::expect_equal(sub("\\*", "", names(clinical_colors)),
                         names(four_group_colors))
})

testthat::test_that("Hall of Shame: a hidden procedure is dropped, not zero", {
  counts <- read_input("procedures_by_board_dec27.csv")
  shown <- build_board_procedures(counts, FALSE)
  testthat::expect_equal(nrow(shown), 11)
  testthat::expect_false(any(shown$surgeon_group == "General OB/GYNs" &
                               shown$procedure == "Urethral bulking"))
  testthat::expect_error(build_board_procedures(
    dplyr::mutate(counts, n_2023 = ifelse(procedure == "Sling", 5, n_2023)),
    FALSE
  ), "under 11")
})

testthat::test_that("the gap checks match the saved ratios", {
  checks <- read_input("gap_checks_by_board_dec27.csv")
  volume_only <- dplyr::filter(saved_ratios, model == "Baseline volume",
                               comparison != "Everyone")
  testthat::expect_equal(checks$risk_ratio[checks$check_order == 2],
                         volume_only$risk_ratio, tolerance = 1e-5)
  testthat::expect_s3_class(plot_board_gaps(checks, FALSE), "ggplot")
  testthat::expect_error(plot_board_gaps(
    dplyr::mutate(checks, conf_low = risk_ratio + 1), FALSE
  ), "outside")
})

testthat::test_that("every figure is written and nothing old is touched", {
  purrr::walk(c("patchwork", "ragg", "forcats"),
              testthat::skip_if_not_installed)
  study_folder <- testthat::test_path("..", "..")
  figure_paths <- suppressMessages(make_four_group_figures(
    file.path(study_folder, "inputs"), file.path(study_folder, "tables"),
    withr::local_tempdir(), 253, FALSE
  ))
  testthat::expect_length(figure_paths, 18)
  testthat::expect_true(all(file.size(figure_paths) > 5000))
})

testthat::test_that("Hall of Shame: billing status by board is refused", {
  checks <- read_input("gap_checks_by_board_dec27.csv")
  testthat::expect_false(any(grepl("billing", checks$check_label)))
  testthat::expect_error(plot_board_gaps(
    dplyr::mutate(checks, check_label = "Only surgeons still billing"), FALSE
  ), "under 11")
})

testthat::test_that("Hall of Shame: one small board hides the other too", {
  work_counts <- tibble::tribble(
    ~training, ~kind_of_work, ~n, ~n_group, ~years,
    "Urology", "Prolapse repair", 4, 162, "2022 to 2023",
    "OB/GYN", "Prolapse repair", 15, 70, "2022 to 2023",
    "Urology", "Cystoscopy", 140, 162, "2022 to 2023",
    "OB/GYN", "Cystoscopy", 12, 70, "2022 to 2023",
    "Urology", "Office visits", 158, 162, "2022 to 2023",
    "OB/GYN", "Office visits", 50, 70, "2022 to 2023"
  )
  shown <- hide_work_by_board(work_counts)
  testthat::expect_equal(shown$n, c("hidden", "hidden", "140", "12", "hidden",
                                    "hidden"))
  testthat::expect_equal(shown$pct[3], "86.4")
})

testthat::test_that("Hall of Shame: 398 in one table and 394 in the figure", {
  # someone on the OB/GYN board's list whom Medicare lists as a urologist is a
  # general urologist in the paper, so the total must not count them either
  groups <- name_board_groups(
    c("Obstetrics & Gynecology", "Urology", "Urology", "Urology",
      "Obstetrics & Gynecology", "Obstetrics & Gynecology"),
    c(TRUE, TRUE, FALSE, FALSE, FALSE, TRUE),
    c(FALSE, FALSE, TRUE, FALSE, FALSE, TRUE)
  )
  testthat::expect_equal(groups, four_group_names[c(1, 3, 2, 3, 4, 1)])
})

testthat::test_that("Hall of Shame: unexpected column names stop the run", {
  connection <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  withr::defer(DBI::dbDisconnect(connection))
  roster_path <- withr::local_tempfile(fileext = ".csv")
  readr::write_csv(tibble::tibble(npi = "1", specialty_name = "URPS"),
                   roster_path)
  wanted <- c("npi", "subspecialty")
  testthat::expect_error(
    stop_on_columns(names(readr::read_csv(roster_path,
                                          show_col_types = FALSE)),
                    wanted, "the OB/GYN board's list"),
    "subspecialty.*It has: npi, specialty_name"
  )
  testthat::expect_silent(stop_on_columns(c("NPI", "Subspecialty"), wanted,
                                          "a list"))
  DBI::dbWriteTable(connection, "medicare_part_b_2023",
                    tibble::tibble(Rndrng_NPI = "1", provider = "Urology"))
  testthat::expect_error(
    check_four_group_columns(connection, list(abog = roster_path,
                                              abu = roster_path), FALSE),
    "It has"
  )
})
