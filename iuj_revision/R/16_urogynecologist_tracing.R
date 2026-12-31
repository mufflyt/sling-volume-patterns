# Traces urogynecologists the way the generalists were traced, as a comparison.
# Definitions follow Part 4 of GENERALIST_PLAN.md.

group_labels <- c("Urogynecologists", "Generalists")
main_outcome <- "Slings visible again"
main_model <- "Baseline volume"
certified_comparison <- "Certified by 2014, trained in OB/GYN"

#' @noRd
define_traced_groups <- function(cohort_volume, baseline_years = 2013:2014,
                                 later_years = 2022:2023, verbose = TRUE) {
  generalists <- define_persistence(cohort_volume, baseline_years, later_years,
                                    verbose, generalist_groups)
  urogynecologists <- define_persistence(
    cohort_volume, baseline_years, later_years, verbose, urps_specialties
  ) |>
    # anyone in both groups was already counted as a generalist
    dplyr::filter(!.data$Rndrng_NPI %in% generalists$Rndrng_NPI)
  later_groups <- cohort_volume |>
    dplyr::summarise(
      ever_urogynecologist = any(.data$specialty_group %in% urps_specialties),
      ever_generalist = any(.data$specialty_group %in% generalist_groups),
      .by = "Rndrng_NPI"
    )
  traced_rows <- dplyr::bind_rows(
    dplyr::mutate(urogynecologists, is_urogynecologist = TRUE),
    dplyr::mutate(generalists, is_urogynecologist = FALSE)
  ) |>
    dplyr::left_join(later_groups, by = "Rndrng_NPI",
                     relationship = "one-to-one") |>
    dplyr::mutate(
      training = ifelse(stringr::str_detect(
        .data$specialty_group, stringr::regex("urology", ignore_case = TRUE)
      ), "Urology", "OB/GYN"),
      changed_group = .data$ever_urogynecologist & .data$ever_generalist
    ) |>
    dplyr::select(-"ever_urogynecologist", -"ever_generalist") |>
    add_baseline_years_seen(cohort_volume, baseline_years) |>
    dplyr::arrange(.data$Rndrng_NPI)
  check_table(traced_rows, "Rndrng_NPI", "Rndrng_NPI", "Traced physicians")
  traced_rows
}

#' @noRd
label_group <- function(is_urogynecologist) {
  ifelse(is_urogynecologist, group_labels[1], group_labels[2])
}

#' @noRd
check_known_generalists <- function(status_rows, known_status,
                                    verbose = TRUE) {
  # same people, same files: the generalists must not change
  found_status <- status_rows |>
    dplyr::filter(!.data$is_urogynecologist) |>
    dplyr::pull("practice_status") |>
    table() |>
    as.integer()
  assertthat::assert_that(
    identical(found_status, as.integer(known_status)),
    msg = paste0("Stop. Generalists by status: ",
                 paste(found_status, collapse = ", "),
                 ", not the ones already reported (",
                 paste(known_status, collapse = ", "), ")")
  )
  log_step("The generalists match the ones already reported",
           verbose = verbose)
  invisible(status_rows)
}

#' @noRd
add_certification_timing <- function(traced_rows, roster_paths,
                                     baseline_end = 2014, min_pct_dated = 90,
                                     verbose = TRUE) {
  # the paper's roster decides who is a urogynecologist; these give only dates
  dated_ids <- dplyr::filter(traced_rows, .data$is_urogynecologist,
                             .data$training == "OB/GYN")$Rndrng_NPI
  dated_rosters <- purrr::map(roster_paths, function(roster_path) {
    assertthat::assert_that(file.exists(roster_path),
                            msg = paste("Roster not found:", roster_path))
    year_rows <- build_certification_years(roster_path, verbose)
    if (is.null(year_rows)) return(NULL)
    dplyr::filter(year_rows, .data$subspecialty == "URPS",
                  .data$npi %in% dated_ids)
  }) |>
    purrr::compact()
  dated_rosters <- dated_rosters[order(-purrr::map_int(dated_rosters, nrow))]
  year_rows <- if (length(dated_rosters) > 0) {
    dated_rosters[[1]]
  } else {
    tibble::tibble(npi = character(), cert_year = integer())
  }
  pct_same_year <- if (length(dated_rosters) > 1) {
    both_rosters <- dplyr::inner_join(
      year_rows, dated_rosters[[2]], by = "npi", relationship = "one-to-one"
    )
    100 * mean(both_rosters$cert_year.x == both_rosters$cert_year.y)
  } else {
    NA_real_
  }
  traced_rows <- traced_rows |>
    dplyr::left_join(dplyr::select(year_rows, "npi", "cert_year"),
                     by = c("Rndrng_NPI" = "npi"),
                     relationship = "one-to-one") |>
    dplyr::mutate(certified_by_baseline = .data$cert_year <= baseline_end) |>
    dplyr::select(-"cert_year")
  known_timing <- traced_rows$certified_by_baseline[
    traced_rows$Rndrng_NPI %in% dated_ids
  ]
  pct_dated <- 100 * sum(!is.na(known_timing)) / max(1, length(dated_ids))
  date_check <- tibble::tibble(
    n_urogynecologists = length(dated_ids),
    n_rosters_with_dates = length(dated_rosters), pct_dated = pct_dated,
    pct_certified_by_baseline = if (all(is.na(known_timing))) {
      NA_real_
    } else {
      100 * mean(known_timing, na.rm = TRUE)
    },
    pct_same_year_in_two_rosters = pct_same_year,
    can_be_read = pct_dated >= min_pct_dated
  )
  log_table(date_check, "Certification dates", verbose)
  list(traced_rows = traced_rows, date_check = date_check)
}

#' @noRd
count_group_status <- function(status_rows, later_years) {
  status_rows |>
    dplyr::mutate(physician_group = label_group(.data$is_urogynecologist)) |>
    dplyr::count(.data$physician_group, .data$practice_status,
                 .drop = FALSE) |>
    dplyr::mutate(
      n_group = sum(.data$n),
      pct = sprintf("%.1f", 100 * .data$n / .data$n_group),
      n = mask_one_way(.data$n), .by = "physician_group"
    ) |>
    dplyr::mutate(
      years_checked = paste(unique(range(later_years)), collapse = " to "),
      practice_status = as.character(.data$practice_status),
      pct = ifelse(.data$n %in% c("<11", "hidden"), "hidden", .data$pct)
    )
}

#' @noRd
count_volume_bands <- function(traced_rows) {
  traced_rows |>
    dplyr::mutate(
      physician_group = label_group(.data$is_urogynecologist),
      volume_band = cut(.data$baseline_volume, c(-Inf, 15, 20, 30, Inf),
                        c("11 to 14", "15 to 19", "20 to 29", "30 or more"),
                        right = FALSE)
    ) |>
    dplyr::summarise(
      n_physicians = dplyr::n(), n_visible = sum(.data$kept_visible),
      n_not_visible = sum(!.data$kept_visible),
      .by = c("physician_group", "volume_band")
    ) |>
    dplyr::arrange(.data$physician_group, .data$volume_band) |>
    dplyr::mutate(pct_visible = sprintf("%.1f", 100 * .data$n_visible /
                                          .data$n_physicians),
                  volume_band = as.character(.data$volume_band)) |>
    dplyr::group_split(.data$physician_group) |>
    purrr::map(hide_small_table,
               split_columns = c("n_visible", "n_not_visible")) |>
    dplyr::bind_rows() |>
    dplyr::mutate(pct_visible = ifelse(
      .data$n_visible %in% c("<11", "hidden"), "hidden", .data$pct_visible
    ), n_physicians = ifelse(.data$n_physicians < 11, "<11",
                             as.character(.data$n_physicians)))
}

#' @noRd
fit_one_group_ratio <- function(model_rows, right_side, n_terms, conf_level) {
  n_rarer <- min(sum(model_rows$has_outcome), sum(!model_rows$has_outcome))
  is_small <- n_rarer < 10 * n_terms ||
    dplyr::n_distinct(model_rows$is_urogynecologist) < 2
  if (is_small) {
    return(tibble::tibble(risk_ratio = NA_real_, conf_low = NA_real_,
                          conf_high = NA_real_, p_value = NA_real_,
                          note = "Too few outcomes"))
  }
  fitted_model <- stats::glm(
    stats::as.formula(paste("as.integer(has_outcome) ~", right_side)),
    family = stats::poisson(), data = model_rows
  )
  robust_test <- lmtest::coeftest(
    fitted_model, vcov. = sandwich::vcovHC(fitted_model, type = "HC1")
  )["is_urogynecologistTRUE", ]
  critical_z <- stats::qnorm(1 - (1 - conf_level) / 2)
  tibble::tibble(
    risk_ratio = exp(robust_test[[1]]),
    conf_low = exp(robust_test[[1]] - critical_z * robust_test[[2]]),
    conf_high = exp(robust_test[[1]] + critical_z * robust_test[[2]]),
    p_value = 2 * stats::pnorm(-abs(robust_test[[1]] / robust_test[[2]])),
    note = ""
  )
}

#' @noRd
fit_group_ratios <- function(traced_rows, conf_level = 0.95, verbose = TRUE) {
  is_obgyn <- traced_rows$training == "OB/GYN"
  comparisons <- list(
    "Everyone" = rep(TRUE, nrow(traced_rows)),
    "Trained in OB/GYN" = is_obgyn, "Trained in urology" = !is_obgyn,
    certified = is_obgyn & (!traced_rows$is_urogynecologist |
                              traced_rows$certified_by_baseline %in% TRUE)
  )
  names(comparisons)[4] <- certified_comparison
  is_billing <- traced_rows$practice_status %in% status_levels[1:2]
  outcomes <- list(
    list(name = main_outcome, value = traced_rows$kept_visible, keep = TRUE),
    list(name = "Slings visible again, among those billing Medicare",
         value = traced_rows$kept_visible, keep = is_billing),
    list(name = "No Medicare activity",
         value = traced_rows$practice_status == status_levels[4], keep = TRUE)
  )
  volume_curve <- "splines::ns(log2(baseline_volume), df = 3)"
  models <- tibble::tribble(
    ~model, ~right_side, ~n_terms,
    "Not adjusted", "is_urogynecologist", 1,
    main_model, paste("is_urogynecologist +", volume_curve), 4,
    "Volume, graduation and sex",
    paste("is_urogynecologist +", volume_curve,
          "+ years_since_graduation + is_female"), 6
  )
  risk_ratios <- purrr::imap(comparisons, function(is_compared, comparison) {
    purrr::map(outcomes, function(outcome) {
      outcome_rows <- traced_rows |>
        dplyr::mutate(has_outcome = outcome$value,
                      is_female = as.integer(.data$sex == "Female")) |>
        dplyr::filter(is_compared & outcome$keep)
      purrr::pmap(models, function(model, right_side, n_terms) {
        model_rows <- outcome_rows
        if (stringr::str_detect(right_side, "is_female")) {
          model_rows <- tidyr::drop_na(
            model_rows, dplyr::all_of(c("years_since_graduation", "is_female"))
          )
        }
        fit_one_group_ratio(model_rows, right_side, n_terms, conf_level) |>
          dplyr::mutate(comparison = comparison, outcome = outcome$name,
                        model = model, n_physicians = nrow(model_rows),
                        .before = 1)
      })
    })
  }) |>
    purrr::list_flatten() |>
    purrr::list_flatten() |>
    dplyr::bind_rows()
  log_table(risk_ratios, "Urogynecologists against generalists", verbose)
}

#' @noRd
summarise_group_capture <- function(traced_rows, max_gap_points = 10) {
  # a characteristic known far more often in one group makes the third model
  # unreadable
  traced_rows |>
    dplyr::summarise(
      `Years since graduation` = 100 *
        mean(!is.na(.data$years_since_graduation)),
      Sex = 100 * mean(!is.na(.data$sex)), .by = "is_urogynecologist"
    ) |>
    dplyr::mutate(physician_group = label_group(.data$is_urogynecologist)) |>
    dplyr::select(-"is_urogynecologist") |>
    tidyr::pivot_longer(-"physician_group", names_to = "characteristic",
                        values_to = "pct_known") |>
    dplyr::mutate(too_uneven = diff(range(.data$pct_known)) > max_gap_points,
                  .by = "characteristic")
}

#' @noRd
describe_traced_groups <- function(traced_rows) {
  traced_rows |>
    dplyr::summarise(
      n_physicians = dplyr::n(),
      n_changed_group = sum(.data$changed_group),
      median_baseline_volume = stats::median(.data$baseline_volume),
      p25_baseline_volume = stats::quantile(.data$baseline_volume, 0.25),
      p75_baseline_volume = stats::quantile(.data$baseline_volume, 0.75),
      .by = c("is_urogynecologist", "training")
    ) |>
    dplyr::mutate(
      physician_group = label_group(.data$is_urogynecologist), .before = 1,
      n_changed_group = ifelse(
        .data$n_changed_group > 0 & .data$n_changed_group < 11, "<11",
        as.character(.data$n_changed_group)
      )
    ) |>
    dplyr::select(-"is_urogynecologist") |>
    dplyr::arrange(.data$physician_group, .data$training)
}

#' @noRd
read_tracing <- function(risk_ratios, dates_can_be_read) {
  # the wording was fixed in the plan, before any result
  low_end <- function(wanted_comparison) {
    dplyr::filter(risk_ratios, .data$comparison == wanted_comparison,
                  .data$outcome == main_outcome,
                  .data$model == main_model)$conf_low
  }
  beyond_volume <- isTRUE(low_end("Everyone") > 1)
  beyond_dates <- isTRUE(dates_can_be_read) &&
    isTRUE(low_end(certified_comparison) > 1)
  tibble::tibble(
    beyond_starting_volume = beyond_volume,
    holds_for_certified_by_2014 = beyond_dates,
    reading = dplyr::case_when(
      !beyond_volume ~ "Starting volume may explain the difference",
      beyond_dates ~ "The loss of generalists is larger than expected",
      TRUE ~ paste("The loss of generalists is larger than starting volume",
                   "explains. Later certification may explain part of it")
    )
  )
}

#' Trace urogynecologists the way the generalists were traced
#'
#' Takes everyone with at least 11 Medicare sling patients in 2013 or 2014 and
#' asks whether slings were visible again in 2022 or 2023 and, if not, whether
#' the physician still billed or prescribed. Compares urogynecologists with
#' generalists, before and after adjustment for starting volume. The Medicare
#' database is opened read-only and only group totals are written.
#'
#' @param input_paths Named list as in [run_activity_analysis()].
#' @param roster_paths Character vector of ABOG rosters that may hold
#'   certification dates. They supply dates only, never who is included.
#' @param step "check" (coverage and dates, no comparison), "trial" (150 of
#'   each group) or "full".
#' @param known_status Integer vector of the four status counts already
#'   reported for generalists. "full" stops if they differ. `NULL` skips it.
#' @param known_ratio The main volume-adjusted ratio already reported and its
#'   two limits, to two decimals. "full" stops if they differ. `NULL` skips it.
#' @param tables_subfolder Name of the folder inside `tables_folder` that gets
#'   the CSV files. "_trial" is added for the trial.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#' @param known_group_counts Physicians whose slings were visible again:
#'   urogynecologists trained in OB/GYN, those trained in urology, general
#'   urologists, general OB/GYNs. Giving them adds the six four-group tables,
#'   and "full" stops if they differ. `NULL` leaves those tables out.
#'
#' @return Named list of tibbles, each also written as a CSV in `tracing`
#'   inside `tables_folder`: `coverage`, `date_check`, `groups`,
#'   `practice_status`, `volume_bands`, `last_visible_count`, `capture`,
#'   `risk_ratios`, `risk_ratios_2023_only`, `reading`, and three on being
#'   seen in one or both starting years: `starting_years_counts`,
#'   `starting_years_ratios` and `starting_years_reading`. "check" returns the
#'   first three and writes nothing. With `known_group_counts`, also
#'   `four_groups_counts`, `four_groups_ratios`, `four_groups_last_counts`,
#'   `four_groups_generalist_ratios`, `four_groups_work` and
#'   `four_groups_active`.
#'
#' @importFrom assertthat assert_that
#' @importFrom DBI dbDisconnect
#' @importFrom dplyr filter mutate summarise count left_join
#' @importFrom lmtest coeftest
#' @importFrom purrr imap iwalk map pmap
#' @importFrom sandwich vcovHC
#' @importFrom splines ns
#' @importFrom tidyr drop_na pivot_longer
#'
#' @examples
#' \dontrun{
#' study_inputs <- list(
#'   repo = "~/sling-volume-patterns", cache = "work/puf_merged.rds",
#'   raw_folder = "data/raw", abog = "abog.csv", abu = "abu.csv",
#'   certyear = "certyear.csv", work_folder = "work",
#'   tables_folder = "tables", doctor_archives = "doctor_files",
#'   medicare_database = "nber_my_duckdb.duckdb"
#' )
#'
#' # Example 1: are the files complete, and how many dates are there?
#' run_tracing_analysis(
#'   input_paths = study_inputs, roster_paths = "abog_with_dates.csv",
#'   step = "check", known_status = NULL, known_ratio = NULL,
#'   tables_subfolder = "tracing", verbose = TRUE,
#'   known_group_counts = NULL
#' )$date_check[, c("pct_dated", "can_be_read")]
#' #>   pct_dated can_be_read
#' #> 1      96.4 TRUE
#'
#' # Example 2: smoke test, 150 physicians from each group, quietly
#' names(run_tracing_analysis(
#'   input_paths = study_inputs, roster_paths = "abog_with_dates.csv",
#'   step = "trial", known_status = NULL, known_ratio = NULL,
#'   tables_subfolder = "tracing", verbose = FALSE,
#'   known_group_counts = NULL
#' ))[1:4]
#' #> [1] "coverage" "date_check" "groups" "practice_status"
#'
#' # Example 3: everyone, without any roster that has dates
#' run_tracing_analysis(
#'   input_paths = study_inputs, roster_paths = character(),
#'   step = "full", known_status = c(78, 232, 31, 57),
#'   known_ratio = c(2.38, 1.92, 2.96), tables_subfolder = "starting_years",
#'   verbose = TRUE, known_group_counts = c(213, 40, 39, 39)
#' )$reading$holds_for_certified_by_2014
#' #> [1] FALSE
#' }
#' @export
run_tracing_analysis <- function(input_paths, roster_paths = character(),
                                 step = c("check", "trial", "full"),
                                 known_status = c(78, 232, 31, 57),
                                 known_ratio = NULL,
                                 tables_subfolder = "tracing",
                                 verbose = TRUE,
                                 known_group_counts = NULL) {
  step <- match.arg(step)
  check_verbose(verbose)
  assertthat::assert_that(is.character(roster_paths),
                          is.null(known_status) || length(known_status) == 4,
                          is.null(known_ratio) || length(known_ratio) == 3,
                          assertthat::is.string(tables_subfolder),
                          is.null(known_group_counts) ||
                            length(known_group_counts) == 4)
  check_update_inputs(input_paths, verbose)
  log_step("Rosters for dates: ", paste(roster_paths, collapse = ", "),
           ". Step: ", step, verbose = verbose)

  # Phase 1: both groups from the same cohort
  study_cohort <- build_generalist_cohort(input_paths, verbose)
  cohort_volume <- study_cohort$cohort_volume
  traced_rows <- define_traced_groups(cohort_volume, 2013:2014, 2022:2023,
                                      verbose)
  if (step == "trial") {
    traced_rows <- dplyr::slice_head(traced_rows, n = 150,
                                     by = "is_urogynecologist")
  }
  dated <- add_certification_timing(traced_rows, roster_paths, 2014, 90,
                                    verbose)
  traced_rows <- dated$traced_rows

  # Phase 2: billing and prescribing, with a check that silence means silence
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  if (!is.null(known_group_counts)) {
    check_four_group_columns(connection, input_paths, verbose)
  }
  activity <- read_medicare_activity(connection, traced_rows$Rndrng_NPI,
                                     2013:2023, verbose)
  traced_volume <- dplyr::filter(
    cohort_volume, .data$Rndrng_NPI %in% traced_rows$Rndrng_NPI
  )
  tracing_tables <- list(
    coverage = check_activity_coverage(traced_volume, activity, 99, verbose),
    date_check = dated$date_check,
    groups = describe_traced_groups(traced_rows)
  )
  if (step == "check") {
    log_table(tracing_tables$groups, "Groups", verbose)
    return(tracing_tables)
  }

  # Phase 3: status, and the generalists must be the ones already reported
  status_rows <- classify_practice(traced_rows, activity, 2022:2023, verbose)
  if (step == "full" && !is.null(known_status)) {
    check_known_generalists(status_rows, known_status, verbose)
  }
  doctor_rows <- read_doctor_archives(input_paths$doctor_archives,
                                      traced_rows$Rndrng_NPI, verbose)
  add_people <- function(rows_with_status) {
    people <- add_characteristics(rows_with_status, study_cohort$surgeon_rows,
                                  doctor_rows, 2013, verbose) |>
      dplyr::select("Rndrng_NPI", "years_since_graduation", "sex")
    dplyr::left_join(rows_with_status, people, by = "Rndrng_NPI",
                     relationship = "one-to-one")
  }
  described_rows <- add_people(status_rows)
  assertthat::assert_that(nrow(described_rows) == nrow(traced_rows))

  # sensitivity: visible in 2023 itself, not in either of two years
  strict_rows <- described_rows |>
    dplyr::mutate(kept_visible = .data$Rndrng_NPI %in%
                    cohort_volume$Rndrng_NPI[cohort_volume$puf_year == 2023]) |>
    dplyr::select(-"practice_status") |>
    classify_practice(activity, 2023, verbose)

  # Phase 4: comparisons
  tracing_tables$practice_status <- dplyr::bind_rows(
    count_group_status(status_rows, 2022:2023),
    count_group_status(strict_rows, 2023)
  )
  tracing_tables$volume_bands <- count_volume_bands(described_rows)
  count_last <- function(kind) {
    summarise_last_count(cohort_volume, dplyr::filter(
      status_rows, .data$is_urogynecologist == kind
    )) |>
      dplyr::mutate(physician_group = label_group(kind), .before = 1)
  }
  tracing_tables$last_visible_count <- dplyr::bind_rows(count_last(TRUE),
                                                        count_last(FALSE))
  tracing_tables$capture <- summarise_group_capture(described_rows, 10)
  tracing_tables$risk_ratios <- fit_group_ratios(described_rows, 0.95, verbose)
  if (step == "full" && !is.null(known_ratio)) {
    check_known_ratio(tracing_tables$risk_ratios, known_ratio, verbose)
  }
  tracing_tables$risk_ratios_2023_only <- fit_group_ratios(strict_rows, 0.95,
                                                           verbose)
  tracing_tables$reading <- read_tracing(tracing_tables$risk_ratios,
                                         dated$date_check$can_be_read)
  tracing_tables$starting_years_counts <- count_starting_years(described_rows)
  tracing_tables$starting_years_ratios <- fit_starting_years(described_rows,
                                                             0.95, verbose)
  tracing_tables$starting_years_reading <- read_starting_years(
    tracing_tables$starting_years_ratios
  )

  # Phase 4b: the same follow-up for the four groups, when it is asked for
  if (!is.null(known_group_counts)) {
    tracing_tables <- c(tracing_tables, build_four_group_tables(
      described_rows, cohort_volume,
      if (step == "full" && !anyNA(known_group_counts)) known_group_counts,
      verbose
    ))
    tracing_tables$four_groups_work <- split_work_by_board(
      connection, described_rows, verbose
    )
    tracing_tables$four_groups_active <- count_active_urogynecologists(
      connection, input_paths, cohort_volume, 2023, verbose
    )
  }

  # Phase 5: write
  tables_folder <- file.path(
    input_paths$tables_folder,
    paste0(tables_subfolder, if (step == "trial") "_trial")
  )
  purrr::iwalk(tracing_tables, function(table_rows, table_name) {
    if (!stringr::str_detect(table_name, "ratios")) {
      log_table(table_rows, table_name, verbose)
    }
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the tracing ", step, " step", verbose = verbose)
  tracing_tables
}
