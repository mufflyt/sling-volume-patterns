# When was a generalist with no Medicare activity in 2022 and 2023 last seen in
# Medicare's files? The last year with a row in the billing file (Part B, more
# than 10 patients) or the prescribing file (Part D, more than 10 claims). It is
# "last observed in Medicare", not a retirement year: a doctor may work on with
# fewer Medicare patients, or with none.

#' @noRd
last_year_periods <- list(
  "2013 to 2015" = 2013:2015, "2016 to 2018" = 2016:2018,
  "2019 to 2021" = 2019:2021
)

#' @noRd
find_last_medicare_year <- function(activity) {
  activity |>
    dplyr::mutate(active_year = ifelse(
      .data$is_billing | .data$is_prescribing, as.integer(.data$year), 0L
    )) |>
    dplyr::summarise(last_year = dplyr::na_if(max(.data$active_year), 0L),
                     .by = "Rndrng_NPI")
}

#' @noRd
describe_years <- function(year_values, part, measure, smallest_shown = 11) {
  n_doctors <- length(year_values)
  quarters <- stats::quantile(year_values, c(0.5, 0.25, 0.75), names = FALSE)
  tibble::tibble(
    part = part, measure = measure,
    n = hide_small(n_doctors, smallest_shown),
    # a median of a small group says too much about one doctor
    shown = if (n_doctors < smallest_shown) "hidden" else
      sprintf("%s (%s to %s)", format(quarters[1]), format(quarters[2]),
              format(quarters[3]))
  )
}

#' @noRd
summarise_last_years <- function(silent_rows, smallest_shown = 11) {
  assertthat::assert_that(
    all(silent_rows$last_year %in% unlist(last_year_periods)),
    msg = "Stop. Every last year must lie in 2013 to 2021"
  )
  n_all <- nrow(silent_rows)
  period_counts <- purrr::map_int(last_year_periods, function(period_years) {
    sum(silent_rows$last_year %in% period_years)
  })
  shown_counts <- if (n_all < smallest_shown) rep("hidden", 3) else
    mask_one_way(period_counts, smallest_shown)
  period_rows <- tibble::tibble(
    part = "Period", measure = paste("Last year", names(last_year_periods)),
    n = shown_counts,
    shown = ifelse(shown_counts == as.character(period_counts),
                   sprintf("%d (%.1f)", period_counts,
                           100 * period_counts / n_all), "hidden")
  )
  is_urology <- silent_rows$specialty_group == "Urology"
  deactivated_rows <- dplyr::filter(silent_rows, !is.na(.data$deactivated_on))
  dplyr::bind_rows(
    describe_years(silent_rows$last_year, "Last year",
                   "Last year in Medicare, all", smallest_shown),
    describe_years(silent_rows$last_year[is_urology], "Last year",
                   "Last year in Medicare, urology", smallest_shown),
    describe_years(silent_rows$last_year[!is_urology], "Last year",
                   "Last year in Medicare, OB/GYN", smallest_shown),
    period_rows,
    describe_years(silent_rows$last_year - silent_rows$last_sling_year,
                   "After slings", "Years from last sling, all",
                   smallest_shown),
    describe_years(
      as.integer(format(deactivated_rows$deactivated_on, "%Y")) -
        deactivated_rows$last_year,
      "Deactivation", "Years from last year to deactivation", smallest_shown
    )
  )
}

#' When were the generalists without Medicare activity last observed?
#'
#' For each generalist with no Medicare activity in 2022 and 2023, takes the
#' last year in Medicare's billing or prescribing files, 2013 to 2021. The year
#' is not a retirement year.
#'
#' @param input_paths Named list as in [run_activity_analysis()].
#' @param report_path Path of the registry's report of deactivated NPIs, used to
#'   compare the two dates. [download_deactivation_report()] gets it.
#' @param step "trial" (150 generalists) or "full".
#' @param expected_counts Numbers of generalists, and of generalists with no
#'   Medicare activity in 2022 and 2023, that "full" must find first. They are
#'   the paper's own.
#' @param smallest_report The report must have at least this many rows.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Tibble with the columns `part`, `measure`, `n` (doctors) and `shown`:
#'   a median with its interquartile range, or a count with its percentage. Also
#'   written as `generalists/activity/last_medicare_year.csv` in
#'   `tables_folder`. Groups of 1 to 10 are hidden.
#'
#' @importFrom assertthat assert_that is.flag
#' @importFrom DBI dbDisconnect
#' @importFrom dplyr bind_rows filter left_join mutate na_if select summarise
#' @importFrom purrr map_int
#' @importFrom rlang .data
#' @importFrom stats quantile
#' @importFrom tibble tibble
#'
#' @examples
#' \dontrun{
#' # 1. Smoke test on 150 generalists
#' run_last_year_check(
#'   input_paths = default_input_paths(), report_path = "report.xlsx",
#'   step = "trial", expected_counts = c(398, 57), smallest_report = 100000,
#'   verbose = TRUE
#' )
#' # 2. Everyone, with a log (the numbers shown are made up)
#' run_last_year_check(
#'   input_paths = default_input_paths(), report_path = "report.xlsx",
#'   step = "full", expected_counts = c(398, 57), smallest_report = 100000,
#'   verbose = TRUE
#' )
#' #>   part      measure                    n  shown
#' #> 1 Last year Last year in Medicare, all 57 2017 (2015 to 2019)
#' #> 4 Period    Last year 2013 to 2015     20 20 (35.1)
#' # 3. Everyone, quietly, for one line of the table
#' last_years <- run_last_year_check(
#'   input_paths = default_input_paths(), report_path = "report.xlsx",
#'   step = "full", expected_counts = c(398, 57), smallest_report = 100000,
#'   verbose = FALSE
#' )
#' last_years$shown[1]
#' #> [1] "2017 (2015 to 2019)"
#' }
#' @export
run_last_year_check <- function(input_paths, report_path,
                                step = c("trial", "full"),
                                expected_counts = c(398, 57),
                                smallest_report = 100000, verbose = TRUE) {
  step <- match.arg(step)
  assertthat::assert_that(assertthat::is.flag(verbose),
                          length(expected_counts) == 2)
  # Phase 1: the same generalists, and the same statuses, as in the paper
  silent_rows <- find_generalist_status(input_paths, step, expected_counts,
                                        verbose) |>
    dplyr::filter(.data$practice_status == status_levels[4]) |>
    dplyr::mutate(Rndrng_NPI = as.character(.data$Rndrng_NPI))

  # Phase 2: their last sling, last year in Medicare, and deactivation
  last_slings <- build_generalist_cohort(input_paths, FALSE)$cohort_volume |>
    dplyr::summarise(last_sling_year = as.integer(max(.data$puf_year)),
                     .by = "Rndrng_NPI") |>
    dplyr::mutate(Rndrng_NPI = as.character(.data$Rndrng_NPI))
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  last_years <- read_medicare_activity(connection, silent_rows$Rndrng_NPI,
                                       2013:2023, verbose = FALSE) |>
    find_last_medicare_year()
  deactivated <- find_deactivated_npis(
    silent_rows$Rndrng_NPI, report_path, by_date = as.Date("2023-12-31"),
    smallest_report, verbose = FALSE
  ) |>
    dplyr::select(Rndrng_NPI = "npi", "deactivated_on")
  dated_rows <- silent_rows |>
    dplyr::left_join(last_slings, by = "Rndrng_NPI",
                     relationship = "one-to-one") |>
    dplyr::left_join(last_years, by = "Rndrng_NPI",
                     relationship = "one-to-one") |>
    dplyr::left_join(deactivated, by = "Rndrng_NPI",
                     relationship = "one-to-one")
  assertthat::assert_that(
    nrow(dated_rows) == nrow(silent_rows),
    all(dated_rows$last_year >= dated_rows$last_sling_year),
    msg = "Stop. A doctor's last year lies before their last observed sling"
  )

  # Phase 3: write group numbers only
  last_year_table <- summarise_last_years(dated_rows)
  write_aggregate(
    last_year_table, "last_medicare_year.csv",
    file.path(input_paths$tables_folder, "generalists", "activity",
              if (step == "trial") "trial" else ""),
    verbose
  )
  log_table(last_year_table, "Last year in Medicare", verbose)
}
