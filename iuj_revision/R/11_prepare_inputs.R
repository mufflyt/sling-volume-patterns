# Rebuilds the study's local inputs from files already on the computer, then
# proves the rebuild twice: against Medicare's own row counts, and against the
# published yearly surgeon counts. The files behind the published 2018 to 2023
# counts were cut off partway, so for those years the rebuilt file is cut at the
# same place before it is compared. The 2% and 3% limits apply to every year.

#' @noRd
build_urology_roster <- function(roster_path, expected_npis = 355,
                                 verbose = TRUE) {
  # the manuscript used 355 urologists: everyone matched to an NPI except the
  # ones marked "not in model" (retired)
  roster_rows <- readr::read_csv(
    roster_path, col_types = readr::cols(.default = readr::col_character())
  )
  assertthat::assert_that(
    all(c("npi", "name", "city", "state", "status") %in% names(roster_rows)),
    msg = paste("The urology roster lacks a needed column:", roster_path)
  )
  urology_rows <- roster_rows |>
    dplyr::filter(stringr::str_detect(.data$npi, "^\\d{10}$"),
                  .data$status != "not in model") |>
    dplyr::distinct(.data$npi, .keep_all = TRUE) |>
    dplyr::transmute(.data$npi, abu_name = .data$name, .data$city, .data$state,
                     source = basename(roster_path))
  log_step("Urology roster: ", nrow(roster_rows), " rows, ",
           nrow(urology_rows), " kept", verbose = verbose)
  assertthat::assert_that(
    nrow(urology_rows) == expected_npis,
    msg = paste("The urology roster has", nrow(urology_rows),
                "physicians, but the manuscript used", expected_npis)
  )
  urology_rows
}

#' @noRd
extract_sling_rows <- function(connection, years, procedure_code = "57288",
                               verbose = TRUE) {
  read_year <- function(table_name, year) {
    field_names <- DBI::dbListFields(connection, table_name)
    absent_columns <- setdiff(puf_columns, field_names)
    assertthat::assert_that(
      length(absent_columns) == 0,
      msg = paste0(table_name, " lacks: ",
                   paste(absent_columns, collapse = ", "))
    )
    wanted_columns <- c(puf_columns,
                        intersect(optional_puf_columns, field_names))
    sling_rows <- DBI::dbGetQuery(connection, sprintf(
      "SELECT DISTINCT %s FROM \"%s\" WHERE CAST(\"HCPCS_Cd\" AS VARCHAR) = '%s'",
      paste0("CAST(\"", wanted_columns, "\" AS VARCHAR) AS \"", wanted_columns,
             "\"", collapse = ", "), table_name, procedure_code
    )) |>
      tibble::as_tibble() |>
      dplyr::mutate(
        Rndrng_NPI = stringr::str_remove(.data$Rndrng_NPI, "\\.0$"),
        dplyr::across(c("Tot_Benes", "Tot_Srvcs", "Avg_Mdcr_Alowd_Amt"),
                      as.numeric),
        puf_year = as.integer(year)
      )
    log_step(table_name, ": ", nrow(sling_rows), " rows, ",
             sum(sling_rows$Tot_Srvcs), " services", verbose = verbose)
    sling_rows
  }
  all_rows <- find_year_tables(connection, "service", years) |>
    purrr::pmap(read_year) |>
    dplyr::bind_rows()
  check_table(all_rows, c("Rndrng_NPI", "puf_year", "Tot_Srvcs"),
              c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"), "Sling rows")
  all_rows
}

#' @noRd
read_cms_counts <- function(file_path, verbose = TRUE) {
  # copied by hand from Medicare's public data interface on December 26 and 27
  cms_counts <- readr::read_csv(
    file_path, col_types = readr::cols(.default = readr::col_double())
  )
  check_table(cms_counts, c("year", "cms_sling_rows"), "year",
              "Medicare row counts")
  log_step("Medicare row counts: ", nrow(cms_counts), " years",
           verbose = verbose)
  cms_counts
}

#' @noRd
check_against_cms <- function(sling_rows, cms_counts, verbose = TRUE) {
  cms_check <- sling_rows |>
    dplyr::summarise(
      rows_found = dplyr::n(), services_found = sum(.data$Tot_Srvcs),
      urology_rows_found = sum(.data$Rndrng_Prvdr_Type == "Urology"),
      urology_services_found = sum(
        .data$Tot_Srvcs[.data$Rndrng_Prvdr_Type == "Urology"]
      ),
      .by = "puf_year"
    ) |>
    dplyr::rename(year = "puf_year") |>
    dplyr::left_join(cms_counts, by = "year", relationship = "one-to-one") |>
    dplyr::mutate(rows_match = dplyr::coalesce(
      .data$rows_found == .data$cms_sling_rows, FALSE
    )) |>
    dplyr::arrange(.data$year)
  log_table(cms_check, "Sling rows compared with Medicare's own count",
            verbose)
  wrong_years <- dplyr::filter(cms_check, !.data$rows_match)
  assertthat::assert_that(
    nrow(wrong_years) == 0,
    msg = paste0("Stop. A year is incomplete. ",
                 paste0(wrong_years$year, ": ", wrong_years$rows_found,
                        " rows, Medicare has ", wrong_years$cms_sling_rows,
                        collapse = "; "))
  )
  if (all(c("cms_urology_rows", "cms_urology_services") %in%
            names(cms_check))) {
    urology_differs <- cms_check |>
      dplyr::filter(.data$urology_rows_found != .data$cms_urology_rows |
                      .data$urology_services_found !=
                        .data$cms_urology_services)
    assertthat::assert_that(
      nrow(urology_differs) == 0,
      msg = paste("Stop. The urology rows differ from Medicare's in",
                  paste(urology_differs$year, collapse = ", "))
    )
  }
  cms_check
}

#' @noRd
count_table_rows <- function(connection, years, cms_counts, verbose = TRUE) {
  # the comparison with other procedures needs whole tables, not only slings.
  # This is a report, not a stop: the sling rows have their own exact check
  table_check <- find_year_tables(connection, "service", years) |>
    purrr::pmap(function(table_name, year) {
      tibble::tibble(year = year, table_rows_found = as.numeric(
        DBI::dbGetQuery(connection, sprintf(
          "SELECT COUNT(*) AS n_rows FROM \"%s\"", table_name
        ))$n_rows
      ))
    }) |>
    dplyr::bind_rows() |>
    dplyr::left_join(dplyr::select(cms_counts, "year",
                                   dplyr::any_of("cms_table_rows")),
                     by = "year", relationship = "one-to-one")
  if ("cms_table_rows" %in% names(table_check)) {
    table_check <- dplyr::mutate(
      table_check, pct_of_medicare = 100 * .data$table_rows_found /
        .data$cms_table_rows
    )
  }
  log_table(table_check, "Rows in each whole Medicare table", verbose)
  table_check
}

#' @noRd
replay_cut_off <- function(provider_volume, published_volume,
                           cut_off_years = 2018:2023, verbose = TRUE) {
  # Medicare sorts its files by NPI, so a download that stopped early loses the
  # highest numbers. One cut per year is chosen from the total alone; the split
  # by specialty is then a real test, because nothing is fitted to it
  cohort_rows <- provider_volume |>
    dplyr::arrange(.data$puf_year, .data$Rndrng_NPI) |>
    dplyr::mutate(running_services = cumsum(.data$annual_sling_count),
                  position = dplyr::row_number(), .by = "puf_year")
  published_totals <- published_volume |>
    dplyr::summarise(published_services = sum(.data$n_services),
                     published_surgeons = sum(.data$n_surgeons),
                     .by = "year")
  cut_offs <- cohort_rows |>
    dplyr::filter(.data$puf_year %in% cut_off_years) |>
    dplyr::inner_join(published_totals, by = c("puf_year" = "year"),
                      relationship = "many-to-one") |>
    dplyr::summarise(
      services_in_full = sum(.data$annual_sling_count),
      surgeons_in_full = dplyr::n(),
      surgeons_kept = .data$position[which.min(abs(
        .data$running_services - .data$published_services
      ))],
      services_kept = .data$running_services[.data$surgeons_kept[1]],
      published_services = .data$published_services[1],
      published_surgeons = .data$published_surgeons[1],
      .by = "puf_year"
    )
  log_table(cut_offs, "Where each published file appears to stop", verbose)
  short_rows <- cohort_rows |>
    dplyr::left_join(dplyr::select(cut_offs, "puf_year", "surgeons_kept"),
                     by = "puf_year", relationship = "many-to-one") |>
    dplyr::filter(is.na(.data$surgeons_kept) |
                    .data$position <= .data$surgeons_kept)
  list(short_rows = short_rows,
       short_volume = summarise_by_specialty(short_rows),
       cut_offs = dplyr::rename(cut_offs, year = "puf_year"))
}

#' @noRd
summarise_by_specialty <- function(provider_volume) {
  provider_volume |>
    dplyr::summarise(n_services = sum(.data$annual_sling_count),
                     n_surgeons = dplyr::n_distinct(.data$Rndrng_NPI),
                     .by = c("puf_year", "specialty_group")) |>
    dplyr::rename(year = "puf_year", specialty = "specialty_group")
}

#' @noRd
measure_reproduction <- function(rebuilt_volume, published_volume, candidate,
                                 max_total_gap_pct = 2,
                                 max_surgeon_gap_pct = 3, verbose = TRUE) {
  compared_rows <- published_volume |>
    dplyr::left_join(
      dplyr::select(rebuilt_volume, "year", "specialty",
                    rebuilt_services = "n_services",
                    rebuilt_surgeons = "n_surgeons"),
      by = c("year", "specialty"), relationship = "one-to-one"
    ) |>
    tidyr::replace_na(list(rebuilt_services = 0, rebuilt_surgeons = 0))
  total_gaps <- compared_rows |>
    dplyr::summarise(gap_pct = 100 * abs(sum(.data$rebuilt_services) /
                                           sum(.data$n_services) - 1),
                     .by = "year")
  # MIGS has three to five surgeons a year, too few for a percentage
  surgeon_gaps <- compared_rows |>
    dplyr::filter(.data$specialty != "MIGS") |>
    dplyr::summarise(gap_pct = 100 * sum(abs(.data$rebuilt_surgeons -
                                               .data$n_surgeons)) /
                       sum(.data$n_surgeons), .by = "specialty")
  log_table(total_gaps, paste(candidate, "yearly service gap, %"), verbose)
  log_table(surgeon_gaps, paste(candidate, "surgeon gap, %"), verbose)
  tibble::tibble(
    candidate = candidate,
    worst_total_gap_pct = max(total_gaps$gap_pct),
    worst_surgeon_gap_pct = max(surgeon_gaps$gap_pct),
    passed = .data$worst_total_gap_pct <= max_total_gap_pct &
      .data$worst_surgeon_gap_pct <= max_surgeon_gap_pct
  )
}

#' Rebuild the study's local inputs and prove that they match the paper
#'
#' Sling rows come from Medicare service tables in a database that is opened
#' read-only. They must equal Medicare's own row count in every year. Then each
#' candidate roster of gynecologists is tried. The one that best reproduces the
#' published surgeon counts is kept, and only if yearly services agree within 2%
#' and each specialty's surgeon counts within 3%. For the years whose published
#' file was cut off, the rebuilt rows are cut at the same place first.
#'
#' @param study_repo Folder with a copy of the study's code.
#' @param medicare_database Path of the database with the service tables.
#' @param urology_roster CSV of urologists certified in urogynecology.
#' @param abog_candidates Paths of one or more gynecologist rosters.
#' @param work_folder Folder for the rebuilt inputs. They stay on the computer.
#' @param published_volume Tibble from `read_annual_specialty_volume()`.
#' @param cms_counts Tibble from `read_cms_counts()`.
#' @param cut_off_years Years whose published file was cut off partway.
#' @param tables_folder Folder for the yearly check tables, or NULL.
#' @param expected_urology_npis Number of urologists the paper reports.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Tibble with one row per candidate roster and its gaps.
#'
#' @importFrom DBI dbGetQuery dbListFields dbDisconnect
#' @importFrom purrr map keep
#' @importFrom dplyr bind_rows mutate filter
#' @importFrom assertthat assert_that
#'
#' @examples
#' \dontrun{
#' published <- read_annual_specialty_volume(
#'   "inputs/annual_specialty_volume_aug18.csv"
#' )
#' medicare_counts <- read_cms_counts("inputs/cms_sling_row_counts.csv")
#' # 1. One roster
#' prepare_study_inputs(
#'   study_repo = "~/sling_study_code",
#'   medicare_database = "nber_my_duckdb.duckdb",
#'   urology_roster = "abu_all_urps_2026-07-22.csv",
#'   abog_candidates = "canonical_abog_npi_LATEST.csv",
#'   work_folder = "work_private", published_volume = published,
#'   cms_counts = medicare_counts, cut_off_years = 2018:2023,
#'   tables_folder = "tables_2024/checks", expected_urology_npis = 355,
#'   verbose = TRUE
#' )
#' # 2. Two rosters: the better match is kept
#' prepare_study_inputs(
#'   study_repo = "~/sling_study_code",
#'   medicare_database = "nber_my_duckdb.duckdb",
#'   urology_roster = "abu_all_urps_2026-07-22.csv",
#'   abog_candidates = c("abog_july.csv", "abog_august.csv"),
#'   work_folder = "work_private", published_volume = published,
#'   cms_counts = medicare_counts, cut_off_years = 2018:2023,
#'   tables_folder = "tables_2024/checks", expected_urology_npis = 355,
#'   verbose = TRUE
#' )
#' # 3. Quietly
#' prepare_study_inputs(
#'   study_repo = "~/sling_study_code",
#'   medicare_database = "nber_my_duckdb.duckdb",
#'   urology_roster = "abu_all_urps_2026-07-22.csv",
#'   abog_candidates = "canonical_abog_npi_LATEST.csv",
#'   work_folder = "work_private", published_volume = published,
#'   cms_counts = medicare_counts, cut_off_years = 2018:2023,
#'   tables_folder = "tables_2024/checks", expected_urology_npis = 355,
#'   verbose = FALSE
#' )$passed
#' }
#' @export
prepare_study_inputs <- function(study_repo, medicare_database, urology_roster,
                                 abog_candidates, work_folder,
                                 published_volume, cms_counts,
                                 cut_off_years = 2018:2023,
                                 tables_folder = NULL,
                                 expected_urology_npis = 355,
                                 verbose = TRUE) {
  check_verbose(verbose)
  log_step("Study code: ", study_repo, "; database: ", medicare_database,
           "; urology roster: ", urology_roster, verbose = verbose)
  abog_candidates <- unique(abog_candidates[file.exists(abog_candidates)])
  assertthat::assert_that(
    length(abog_candidates) > 0, file.exists(urology_roster),
    msg = "Stop. A roster was not found."
  )
  dir.create(work_folder, recursive = TRUE, showWarnings = FALSE)
  in_work <- function(file_name) file.path(work_folder, file_name)

  # Phase 1: the urology roster
  readr::write_csv(
    build_urology_roster(urology_roster, expected_urology_npis, verbose),
    in_work("abu_urps_npi.csv")
  )

  # Phase 2: sling rows, 2013 to 2023, and 2024 if it is there
  connection <- open_medicare_database(medicare_database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  sling_rows <- extract_sling_rows(connection, 2013:2023, "57288", verbose)
  cms_check <- check_against_cms(sling_rows, cms_counts, verbose)
  table_check <- count_table_rows(connection, 2013:2023, cms_counts, verbose)
  has_2024 <- "medicare_part_b_by_service_2024" %in%
    DBI::dbListTables(connection)
  log_step("2024 service table in the database: ", has_2024, verbose = verbose)

  # Phase 3: which gynecologist roster reproduces the paper?
  study_code <- load_study_code(study_repo)
  roster_trials <- purrr::map(abog_candidates, function(abog_path) {
    replayed <- classify_cohort(study_code, sling_rows, list(
      abog = normalizePath(abog_path),
      abu = normalizePath(in_work("abu_urps_npi.csv"))
    ))$provider_volume |>
      replay_cut_off(published_volume, cut_off_years, verbose)
    replayed$roster_check <- measure_reproduction(
      replayed$short_volume, published_volume, basename(abog_path), 2, 3,
      verbose
    )
    replayed
  })
  candidate_checks <- purrr::map(roster_trials, "roster_check") |>
    dplyr::bind_rows() |>
    dplyr::mutate(chosen = dplyr::row_number() ==
                    which.min(.data$worst_surgeon_gap_pct))
  log_table(candidate_checks, "Rosters compared with the paper", verbose)
  assertthat::assert_that(
    candidate_checks$passed[candidate_checks$chosen],
    msg = paste("Stop. No roster reproduces the published counts closely",
                "enough. The table above shows the gaps.")
  )

  # Phase 4: write, only after the proof
  if (!is.null(tables_folder)) {
    write_aggregate(cms_check, "medicare_row_counts.csv", tables_folder,
                    verbose)
    write_aggregate(table_check, "whole_table_rows.csv", tables_folder,
                    verbose)
    write_aggregate(roster_trials[[which(candidate_checks$chosen)]]$cut_offs,
                    "published_file_cut_offs.csv", tables_folder, verbose)
    write_aggregate(candidate_checks, "roster_check.csv", tables_folder,
                    verbose)
  }
  chosen_path <- abog_candidates[candidate_checks$chosen]
  saveRDS(sling_rows, in_work("puf_merged.rds"))
  file.copy(chosen_path, in_work("abog_npi.csv"), overwrite = TRUE)
  if (has_2024) {
    rows_2024 <- extract_sling_rows(connection, 2024, "57288", verbose)
    check_against_cms(rows_2024, cms_counts, verbose)
    saveRDS(rows_2024, in_work("puf_2024_57288.rds"))
  }
  log_step("Inputs written to ", normalizePath(work_folder), verbose = verbose)
  candidate_checks
}

#' @noRd
default_input_paths <- function() {
  # a variable wins, then a rebuilt file, then the study repository's own path
  path_or <- function(variable_name, default_path) {
    path.expand(Sys.getenv(variable_name, unset = default_path))
  }
  work_folder <- path_or("SLING_WORK_FOLDER", "work_private")
  study_repo <- path_or("SLING_REPO", "~/sling_study_code")
  rebuilt_or <- function(variable_name, rebuilt_name, ...) {
    rebuilt_path <- file.path(work_folder, rebuilt_name)
    path_or(variable_name, if (file.exists(rebuilt_path)) {
      normalizePath(rebuilt_path)
    } else {
      file.path(study_repo, "data", ...)
    })
  }
  list(
    repo = study_repo,
    cache = rebuilt_or("SLING_CACHE", "puf_merged.rds", "cache",
                       "puf_merged.rds"),
    raw_folder = path_or("SLING_RAW_FOLDER",
                         file.path(study_repo, "data", "raw")),
    abog = rebuilt_or("SLING_ABOG", "abog_npi.csv", "canonical_abog",
                      "canonical_abog_npi_LATEST.csv"),
    abu = rebuilt_or("SLING_ABU", "abu_urps_npi.csv", "abu_urology",
                     "abu_urps_npi_LATEST.csv"),
    certyear = rebuilt_or("SLING_CERTYEAR", "abog_certification_years.csv",
                          "canonical_abog",
                          "abog_subspecialty_certyear_LATEST.csv"),
    work_folder = work_folder,
    tables_folder = path_or("SLING_TABLES_FOLDER", "tables_2024"),
    doctor_archives = path_or("SLING_DOCTOR_FILES", "doctor_files"),
    medicare_database = path_or(
      "SLING_MEDICARE_DB",
      "/Volumes/MufflySamsung/DuckDB/nber_my_duckdb.duckdb"
    )
  )
}
