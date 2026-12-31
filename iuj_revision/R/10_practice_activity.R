# Did generalists whose slings are no longer visible leave practice, or only do
# fewer slings? Uses all of their Medicare billing and prescribing. Definitions
# follow the second part of GENERALIST_PLAN.md.

#' @noRd
status_levels <- c("Slings still visible",
                   "Billing Medicare, slings not visible",
                   "Prescribing only", "No Medicare activity")

#' @noRd
work_codes <- list(
  "Prolapse repair" = c("57120", "57240", "57250", "57260", "57265", "57268",
                        "57270", "57280", "57282", "57283", "57284", "57285",
                        "57423", "57425"),
  "Urethral bulking" = "51715",
  "Sling revision or removal" = "57287",
  "Urodynamics" = c("51725", "51726", "51727", "51728", "51729", "51741",
                    "51784", "51797"),
  "Cystoscopy" = "52000",
  "Bladder botulinum toxin" = "52287",
  "Nerve stimulation for bladder" = c("64561", "64566", "64581", "64590"),
  "Hysterectomy" = c("58150", "58180", "58260", "58262", "58291", "58541",
                     "58542", "58543", "58544", "58550", "58552", "58553",
                     "58554", "58570", "58571", "58572", "58573"),
  "Office visits" = c("99201", "99202", "99203", "99204", "99205", "99211",
                      "99212", "99213", "99214", "99215")
)

#' @noRd
table_patterns <- c(
  part_b = "^medicare_part_b_(20\\d{2})(_physicians_only)?$",
  part_d = "^MUP_DPR_RY\\d+_P\\d+_V\\d+_DY(\\d{2})_NPI(_csv_\\d+)?$",
  service = "^medicare_part_b_by_service_(20\\d{2})$"
)

#' @noRd
open_medicare_database <- function(database_path) {
  assertthat::assert_that(
    file.exists(database_path),
    msg = paste("Medicare database not found:", database_path)
  )
  # read-only: nothing in the shared database is changed
  if (stringr::str_ends(database_path, "sqlite")) {
    return(DBI::dbConnect(RSQLite::SQLite(), database_path,
                          flags = RSQLite::SQLITE_RO))
  }
  DBI::dbConnect(duckdb::duckdb(), dbdir = database_path, read_only = TRUE)
}

#' @noRd
find_year_tables <- function(connection, kind, years) {
  # exactly one table for each year, because a gap would look like retirement
  year_tables <- tibble::tibble(table_name = DBI::dbListTables(connection)) |>
    dplyr::mutate(year = as.integer(stringr::str_match(
      .data$table_name, table_patterns[[kind]]
    )[, 2])) |>
    dplyr::filter(!is.na(.data$year)) |>
    dplyr::mutate(year = .data$year + ifelse(.data$year < 100, 2000L, 0L)) |>
    dplyr::filter(.data$year %in% years) |>
    dplyr::arrange(.data$year)
  if (kind == "part_b") {
    # the full table is preferred over its physicians-only copy
    year_tables <- dplyr::slice_min(year_tables, nchar(.data$table_name),
                                    n = 1, by = "year")
  }
  tables_per_year <- table(factor(year_tables$year, levels = years))
  assertthat::assert_that(
    all(tables_per_year == 1),
    msg = paste0("Need one ", kind, " table for each year. Check: ", paste(
      names(tables_per_year)[tables_per_year != 1], collapse = ", "
    ))
  )
  year_tables
}

#' @noRd
pick_npi_column <- function(connection, table_name) {
  field_names <- DBI::dbListFields(connection, table_name)
  npi_column <- field_names[tolower(field_names) %in%
                              c("npi", "rndrng_npi", "prscrbr_npi")]
  assertthat::assert_that(length(npi_column) == 1,
                          msg = paste("No single NPI column in", table_name))
  npi_column
}

#' @noRd
write_physician_query <- function(connection, table_name, selected_column,
                                  physician_ids, extra_condition = "") {
  assertthat::assert_that(all(stringr::str_detect(physician_ids, "^\\d+$")))
  # NPIs are text in some tables and decimals in others; DISTINCT drops rows
  # that were imported twice
  npi_text <- sprintf("replace(CAST(\"%s\" AS VARCHAR), '.0', '')",
                      pick_npi_column(connection, table_name))
  sprintf(
    "SELECT DISTINCT %s AS physician_id, \"%s\" AS measure FROM \"%s\" WHERE %s IN (%s)%s",
    npi_text, selected_column, table_name, npi_text,
    paste0("'", physician_ids, "'", collapse = ", "), extra_condition
  )
}

#' @noRd
read_medicare_activity <- function(connection, physician_ids, years,
                                   verbose = TRUE) {
  read_kind <- function(kind, measured_column) {
    kind_rows <- find_year_tables(connection, kind, years) |>
      purrr::pmap(function(table_name, year) {
        yearly_rows <- DBI::dbGetQuery(connection, write_physician_query(
          connection, table_name, measured_column, physician_ids
        )) |>
          tibble::as_tibble() |>
          # a year without any of these physicians comes back untyped
          dplyr::mutate(physician_id = as.character(.data$physician_id),
                        measure = as.numeric(.data$measure), year = year)
        log_step(table_name, ": ", nrow(yearly_rows), " of ",
                 length(physician_ids), " physicians", verbose = verbose)
        yearly_rows
      }) |>
      dplyr::bind_rows()
    check_table(kind_rows, c("physician_id", "year", "measure"),
                c("physician_id", "year"), kind)
    kind_rows
  }
  billing_rows <- read_kind("part_b", "Tot_Benes") |>
    dplyr::transmute(Rndrng_NPI = .data$physician_id, .data$year,
                     is_billing = TRUE, n_patients = as.numeric(.data$measure))
  prescribing_rows <- read_kind("part_d", "Tot_Clms") |>
    dplyr::transmute(Rndrng_NPI = .data$physician_id, .data$year,
                     is_prescribing = TRUE)
  tidyr::expand_grid(Rndrng_NPI = physician_ids, year = as.integer(years)) |>
    dplyr::left_join(billing_rows, by = c("Rndrng_NPI", "year"),
                     relationship = "one-to-one") |>
    dplyr::left_join(prescribing_rows, by = c("Rndrng_NPI", "year"),
                     relationship = "one-to-one") |>
    tidyr::replace_na(list(is_billing = FALSE, is_prescribing = FALSE))
}

#' @noRd
check_activity_coverage <- function(cohort_volume, activity,
                                    min_pct_found = 99, verbose = TRUE) {
  # anyone with a visible sling billed Medicare that year, so the files must
  # show it; otherwise "no activity" cannot be trusted
  coverage <- cohort_volume |>
    dplyr::distinct(.data$Rndrng_NPI, year = .data$puf_year) |>
    dplyr::inner_join(activity, by = c("Rndrng_NPI", "year")) |>
    dplyr::summarise(
      n_surgeons = dplyr::n(), pct_found = 100 * mean(.data$is_billing),
      pct_prescribing = 100 * mean(.data$is_prescribing), .by = "year"
    ) |>
    dplyr::arrange(.data$year)
  log_table(coverage, "Sling surgeons found in the billing files", verbose)
  assertthat::assert_that(
    all(coverage$pct_found >= min_pct_found),
    msg = paste("Stop. Some surgeons with a visible sling are absent from the",
                "billing files, so silence would not mean anything.")
  )
  coverage
}

#' @noRd
classify_practice <- function(outcome_rows, activity,
                              later_years = 2022:2023, verbose = TRUE) {
  later_activity <- activity |>
    dplyr::filter(.data$year %in% later_years) |>
    dplyr::summarise(any_billing = any(.data$is_billing),
                     any_prescribing = any(.data$is_prescribing),
                     .by = "Rndrng_NPI")
  status_rows <- outcome_rows |>
    dplyr::left_join(later_activity, by = "Rndrng_NPI",
                     relationship = "one-to-one") |>
    dplyr::mutate(practice_status = factor(dplyr::case_when(
      .data$kept_visible ~ status_levels[1],
      .data$any_billing ~ status_levels[2],
      .data$any_prescribing ~ status_levels[3], TRUE ~ status_levels[4]
    ), levels = status_levels)) |>
    dplyr::select(-"any_billing", -"any_prescribing")
  assertthat::assert_that(nrow(status_rows) == nrow(outcome_rows))
  log_step("Practice status set for ", nrow(status_rows), " physicians",
           verbose = verbose)
  status_rows
}

#' @noRd
hide_small_table <- function(counts, split_columns, smallest_shown = 11) {
  # split_columns add up to a shown total, so a row hides both or neither, and
  # a column never hides exactly one cell
  values <- as.matrix(counts[split_columns])
  hidden <- values < smallest_shown & values > 0
  repeat {
    before <- hidden
    hidden[rowSums(hidden) > 0, ] <- TRUE
    if (sum(hidden[, 1]) == 1 && nrow(values) > 1) {
      open_rows <- which(!hidden[, 1])
      hidden[open_rows[which.min(rowSums(values)[open_rows])], ] <- TRUE
    }
    if (identical(before, hidden)) break
  }
  purrr::reduce(split_columns, function(masked_counts, column) {
    masked_counts[[column]] <- dplyr::case_when(
      hidden[, column] & values[, column] < smallest_shown ~
        paste0("<", smallest_shown),
      hidden[, column] ~ "hidden", TRUE ~ as.character(values[, column])
    )
    masked_counts
  }, .init = counts)
}

#' @noRd
mask_one_way <- function(values, smallest_shown = 11) {
  is_small <- values < smallest_shown & values > 0
  shown_values <- as.character(values)
  shown_values[is_small] <- paste0("<", smallest_shown)
  if (sum(is_small) == 1 && sum(values > 0) > 1) {
    open_cells <- which(!is_small & values > 0)
    shown_values[open_cells[which.min(values[open_cells])]] <- "hidden"
  }
  shown_values
}

#' @noRd
summarise_status <- function(outcome_rows, activity, year_windows,
                             verbose = TRUE) {
  # the main window is two silent years; the others test that choice
  purrr::map(year_windows, function(later_years) {
    status_counts <- classify_practice(outcome_rows, activity, later_years,
                                       verbose) |>
      dplyr::summarise(
        n_all = dplyr::n(), n_urology = sum(.data$specialty_group == "Urology"),
        n_obgyn = sum(.data$specialty_group != "Urology"),
        .by = "practice_status"
      ) |>
      tidyr::complete(.data$practice_status, fill = list(
        n_all = 0, n_urology = 0, n_obgyn = 0
      )) |>
      dplyr::mutate(
        practice_status = as.character(.data$practice_status),
        pct_all = sprintf("%.1f", 100 * .data$n_all / sum(.data$n_all))
      )
    masked_total <- mask_one_way(status_counts$n_all)
    status_counts |>
      hide_small_table(c("n_urology", "n_obgyn")) |>
      dplyr::mutate(
        years_checked = paste(unique(range(later_years)), collapse = " to "),
        n_all = masked_total,
        pct_all = ifelse(.data$n_all %in% c("<11", "hidden"), "hidden",
                         .data$pct_all)
      )
  }) |>
    dplyr::bind_rows()
}

#' @noRd
summarise_years_after <- function(cohort_volume, physician_ids, activity,
                                  max_years_after = 5, last_year = 2023,
                                  verbose = TRUE) {
  last_visible <- cohort_volume |>
    dplyr::filter(.data$Rndrng_NPI %in% physician_ids) |>
    dplyr::summarise(last_sling_year = max(.data$puf_year), .by = "Rndrng_NPI")
  follow_up <- tidyr::expand_grid(
    last_visible, years_after = seq_len(max_years_after)
  ) |>
    dplyr::mutate(year = as.integer(.data$last_sling_year +
                                      .data$years_after)) |>
    dplyr::filter(.data$year <= last_year) |>
    dplyr::left_join(activity, by = c("Rndrng_NPI", "year"),
                     relationship = "one-to-one") |>
    dplyr::summarise(
      n_physicians = dplyr::n(), n_billing = sum(.data$is_billing),
      n_prescribing_only = sum(!.data$is_billing & .data$is_prescribing),
      n_no_activity = sum(!.data$is_billing & !.data$is_prescribing),
      .by = "years_after"
    ) |>
    dplyr::arrange(.data$years_after)
  log_step("Follow-up built for ", nrow(last_visible), " physicians",
           verbose = verbose)
  follow_up
}

#' @noRd
hide_years_after <- function(follow_up) {
  count_columns <- c("n_billing", "n_prescribing_only", "n_no_activity")
  follow_up |>
    tidyr::pivot_longer(dplyr::all_of(count_columns), names_to = "state",
                        values_to = "n") |>
    dplyr::mutate(
      pct = sprintf("%.1f", 100 * .data$n / .data$n_physicians),
      n = mask_one_way(.data$n), .by = "years_after"
    ) |>
    dplyr::mutate(
      pct = ifelse(.data$n %in% c("<11", "hidden"), "hidden", .data$pct),
      state = stringr::str_remove(.data$state, "^n_")
    )
}

#' @noRd
summarise_last_count <- function(cohort_volume, status_rows) {
  # a last visible count near 11 means that a small drop is enough to hide it
  cohort_volume |>
    dplyr::semi_join(dplyr::filter(status_rows, !.data$kept_visible),
                     by = "Rndrng_NPI") |>
    dplyr::slice_max(.data$puf_year, n = 1, by = "Rndrng_NPI") |>
    dplyr::inner_join(dplyr::select(status_rows, "Rndrng_NPI",
                                    "practice_status"), by = "Rndrng_NPI") |>
    dplyr::mutate(last_visible_count = dplyr::case_when(
      .data$annual_sling_count < 15 ~ "11 to 14",
      .data$annual_sling_count < 20 ~ "15 to 19", TRUE ~ "20 or more"
    )) |>
    dplyr::count(.data$practice_status, .data$last_visible_count) |>
    dplyr::mutate(n_group = sum(.data$n), n = mask_one_way(.data$n),
                  .by = "practice_status") |>
    dplyr::mutate(n_group = ifelse(.data$n_group < 11, "<11",
                                   as.character(.data$n_group)),
                  practice_status = as.character(.data$practice_status))
}

#' @noRd
summarise_patient_change <- function(status_rows, activity,
                                     baseline_years = 2013:2014,
                                     later_years = 2022:2023) {
  # all Medicare patients, not only sling patients: did the practice shrink?
  activity |>
    dplyr::filter(.data$is_billing) |>
    dplyr::summarise(
      baseline_patients = mean(.data$n_patients[.data$year %in%
                                                  baseline_years]),
      later_patients = mean(.data$n_patients[.data$year %in% later_years]),
      .by = "Rndrng_NPI"
    ) |>
    tidyr::drop_na() |>
    dplyr::inner_join(status_rows, by = "Rndrng_NPI") |>
    dplyr::summarise(
      n_physicians = dplyr::n(),
      median_baseline_patients = stats::median(.data$baseline_patients),
      median_later_patients = stats::median(.data$later_patients),
      median_pct_change = stats::median(
        100 * (.data$later_patients / .data$baseline_patients - 1)
      ),
      .by = "practice_status"
    ) |>
    dplyr::filter(.data$n_physicians >= 11) |>
    dplyr::mutate(practice_status = as.character(.data$practice_status))
}

#' @noRd
read_kinds_of_work <- function(connection, physician_ids, years,
                               verbose = TRUE) {
  code_lookup <- purrr::imap(work_codes, function(codes, kind) {
    tibble::tibble(code = codes, kind_of_work = kind)
  }) |>
    dplyr::bind_rows()
  code_condition <- sprintf(
    " AND CAST(\"HCPCS_Cd\" AS VARCHAR) IN (%s)",
    paste0("'", code_lookup$code, "'", collapse = ", ")
  )
  work_rows <- find_year_tables(connection, "service", years) |>
    purrr::pmap(function(table_name, year) {
      DBI::dbGetQuery(connection, write_physician_query(
        connection, table_name, "HCPCS_Cd", physician_ids, code_condition
      )) |>
        dplyr::mutate(measure = as.character(.data$measure))
    }) |>
    dplyr::bind_rows() |>
    dplyr::inner_join(code_lookup, by = c("measure" = "code"),
                      relationship = "many-to-one") |>
    dplyr::distinct(Rndrng_NPI = .data$physician_id, .data$kind_of_work)
  log_step("Kinds of work found: ", nrow(work_rows), " physician and kind ",
           "pairs in ", min(years), " to ", max(years), verbose = verbose)
  work_rows
}

#' @noRd
summarise_work <- function(connection, status_rows, verbose = TRUE) {
  billing_rows <- dplyr::filter(status_rows,
                                .data$practice_status %in% status_levels[1:2])
  purrr::map(list(2013:2014, 2022:2023), function(years) {
    read_kinds_of_work(connection, billing_rows$Rndrng_NPI, years, verbose) |>
      dplyr::inner_join(billing_rows, by = "Rndrng_NPI") |>
      dplyr::count(.data$practice_status, .data$kind_of_work) |>
      dplyr::mutate(years = paste(range(years), collapse = " to "))
  }) |>
    dplyr::bind_rows() |>
    dplyr::left_join(
      dplyr::count(billing_rows, .data$practice_status, name = "n_group"),
      by = "practice_status", relationship = "many-to-one"
    ) |>
    dplyr::mutate(
      pct = ifelse(.data$n < 11, "hidden",
                   sprintf("%.1f", 100 * .data$n / .data$n_group)),
      n = ifelse(.data$n < 11, "<11", as.character(.data$n)),
      practice_status = as.character(.data$practice_status)
    )
}

#' @noRd
read_deactivated <- function(connection, status_rows, verbose = TRUE) {
  # optional outside check: did the physician's NPI end?
  deactivated_rows <- tryCatch(
    DBI::dbGetQuery(connection, paste0(
      "SELECT replace(CAST(npi AS VARCHAR), '.0', '') AS physician_id ",
      "FROM credentials.retirement_signals_pivot WHERE has_nppes_deactivation"
    )),
    error = function(condition) NULL
  )
  if (is.null(deactivated_rows)) {
    log_step("No NPI deactivation table, so that check is skipped",
             verbose = verbose)
    return(NULL)
  }
  status_rows |>
    dplyr::summarise(
      n_group = dplyr::n(),
      n_npi_ended = sum(.data$Rndrng_NPI %in% deactivated_rows$physician_id),
      .by = "practice_status"
    ) |>
    dplyr::mutate(
      n_npi_ended = ifelse(.data$n_npi_ended > 0 & .data$n_npi_ended < 11,
                           "<11", as.character(.data$n_npi_ended)),
      n_group = ifelse(.data$n_group < 11, "<11", as.character(.data$n_group)),
      practice_status = as.character(.data$practice_status)
    )
}

#' Split generalists without visible slings by whether they still practice
#'
#' @param input_paths Named list as in [run_generalist_analysis()], plus
#'   `medicare_database`, the path of the DuckDB file that holds Medicare's
#'   yearly billing, prescribing and service tables. It is opened read-only.
#' @param step "check" (are all years there, and is every sling surgeon found?),
#'   "trial" (150 physicians) or "full".
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Named list of tibbles, each also written as a CSV in
#'   `generalists/activity` inside `tables_folder`.
#'
#' @importFrom DBI dbConnect dbDisconnect dbGetQuery dbListTables
#' @importFrom duckdb duckdb
#' @importFrom dplyr filter mutate summarise
#' @importFrom purrr iwalk compact
#' @importFrom assertthat assert_that
#'
#' @examples
#' \dontrun{
#' study_inputs <- list(
#'   repo = "~/sling-volume-patterns", cache = "data/cache/puf_merged.rds",
#'   raw_folder = "data/raw", abog = "abog.csv", abu = "abu.csv",
#'   certyear = "certyear.csv", work_folder = "work",
#'   tables_folder = "tables", doctor_archives = "doctor_files",
#'   medicare_database = "nber_my_duckdb.duckdb"
#' )
#' # 1. Are the billing files complete?
#' run_activity_analysis(
#'   input_paths = study_inputs, step = "check", verbose = TRUE
#' )$coverage
#' # 2. Smoke test
#' run_activity_analysis(
#'   input_paths = study_inputs, step = "trial", verbose = TRUE
#' )
#' # 3. Everything, quietly
#' run_activity_analysis(
#'   input_paths = study_inputs, step = "full", verbose = FALSE
#' )$practice_status
#' }
#' @export
run_activity_analysis <- function(input_paths,
                                  step = c("check", "trial", "full"),
                                  verbose = TRUE) {
  step <- match.arg(step)
  check_verbose(verbose)
  check_update_inputs(input_paths, verbose)

  # Phase 1: the same cohort as the generalist analysis
  generalist_cohort <- build_generalist_cohort(input_paths, verbose)
  cohort_volume <- dplyr::filter(generalist_cohort$cohort_volume,
                                 .data$specialty_group %in% generalist_groups)
  outcome_rows <- generalist_cohort$outcome_rows
  if (step == "trial") {
    outcome_rows <- dplyr::slice_head(outcome_rows, n = 150)
  }
  # later rows count even if the physician's group changed after the baseline
  baseline_volume <- dplyr::filter(
    generalist_cohort$cohort_volume,
    .data$Rndrng_NPI %in% outcome_rows$Rndrng_NPI
  )

  # Phase 2: billing and prescribing, with a check that silence means silence
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  find_year_tables(connection, "service", c(2013:2014, 2022:2023))
  activity <- read_medicare_activity(connection, outcome_rows$Rndrng_NPI,
                                     2013:2023, verbose)
  activity_tables <- list(
    coverage = check_activity_coverage(baseline_volume, activity, 99, verbose)
  )
  if (step == "check") {
    return(invisible(activity_tables))
  }

  # Phase 3: left practice, or fewer slings?
  status_rows <- classify_practice(outcome_rows, activity, 2022:2023, verbose)
  activity_tables$practice_status <- summarise_status(
    outcome_rows, activity, list(2022:2023, 2021:2023, 2023), verbose
  )
  activity_tables$years_after_last_sling <- summarise_years_after(
    baseline_volume,
    status_rows$Rndrng_NPI[!status_rows$kept_visible], activity, 5, 2023,
    verbose
  ) |>
    hide_years_after()
  activity_tables$last_visible_count <- summarise_last_count(baseline_volume,
                                                             status_rows)
  activity_tables$patient_change <- summarise_patient_change(status_rows,
                                                             activity)
  activity_tables$kinds_of_work <- summarise_work(connection, status_rows,
                                                  verbose)
  activity_tables$npi_ended <- read_deactivated(connection, status_rows,
                                                verbose)

  # Phase 4: who keeps doing slings, among those still billing Medicare?
  doctor_rows <- read_doctor_archives(input_paths$doctor_archives,
                                      outcome_rows$Rndrng_NPI, verbose)
  described_rows <- status_rows |>
    dplyr::filter(.data$practice_status %in% status_levels[1:2]) |>
    dplyr::select(-"practice_status") |>
    add_characteristics(generalist_cohort$surgeon_rows, doctor_rows, 2013,
                        verbose)
  activity_tables$capture_still_billing <- summarise_capture(described_rows, 10,
                                                             verbose)
  activity_tables$counts_still_billing <- hide_small_cells(
    count_by_characteristic(described_rows)
  )
  activity_tables$risk_ratios_still_billing <- fit_persistence_models(
    described_rows, 0.95, verbose
  ) |>
    mark_readable(activity_tables$capture_still_billing)

  # Phase 5: write
  activity_tables <- purrr::compact(activity_tables)
  tables_folder <- file.path(input_paths$tables_folder, "generalists",
                             "activity", if (step == "trial") "trial" else "")
  purrr::iwalk(activity_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the practice activity ", step, " step", verbose = verbose)
  activity_tables
}
