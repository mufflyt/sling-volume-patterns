# Finds the year each gynecologist was certified in a subspecialty. The roster
# that reproduces the paper's surgeon counts may hold no dates, so the dates may
# come from another roster, but only from one that also reproduces the paper's
# certification-gated share.

#' @noRd
build_certification_years <- function(abog_path, verbose = TRUE) {
  # same rules as scripts/build_abog_certyear_crosswalk.R in the study
  abog_rows <- readr::read_csv(
    abog_path, col_types = readr::cols(.default = readr::col_character())
  )
  absent_columns <- setdiff(c("npi", "subspecialty", "sub1startdate"),
                            names(abog_rows))
  if (length(absent_columns) > 0) {
    log_step("No certification dates in ", abog_path, ", which lacks: ",
             paste(absent_columns, collapse = ", "), verbose = verbose)
    return(NULL)
  }
  year_rows <- abog_rows |>
    dplyr::filter(
      stringr::str_detect(.data$subspecialty,
                          "^Female Pelvic Medicine (and|&) Reconst|^MIG$"),
      !is.na(.data$npi), !is.na(.data$sub1startdate)
    ) |>
    dplyr::transmute(
      npi = stringr::str_remove(stringr::str_trim(.data$npi), "\\.0$"),
      subspecialty = ifelse(.data$subspecialty == "MIG", "MIGS", "URPS"),
      cert_year = readr::parse_integer(
        stringr::str_extract(.data$sub1startdate, "^\\d{4}")
      )
    ) |>
    dplyr::filter(!is.na(.data$cert_year), .data$cert_year >= 2011) |>
    dplyr::distinct(.data$npi, .data$subspecialty, .keep_all = TRUE)
  log_step("Certification years in ", abog_path, ": ", nrow(year_rows),
           " physicians", verbose = verbose)
  if (nrow(year_rows) == 0) NULL else year_rows
}

#' @noRd
calculate_gated_share <- function(study_code, cohort_volume,
                                  certification_years) {
  # ABOG certification counts from its year; the ABU pathway stays fixed
  fixed_and_gated <- study_code$assign_time_varying_certgated(
    dplyr::mutate(cohort_volume, fixed_group = .data$specialty_group,
                  specialty_group = dplyr::case_when(
                    .data$specialty_group == "URPS (urology)" ~ "URPS",
                    .data$specialty_group %in% c("URPS (OB/GYN)", "MIGS") ~
                      "General OB/GYN",
                    TRUE ~ .data$specialty_group
                  )),
    "puf_year", certification_years
  )
  assertthat::assert_that(nrow(fixed_and_gated) == nrow(cohort_volume))
  fixed_and_gated |>
    dplyr::summarise(
      fixed_membership_pct = 100 * sum(.data$annual_sling_count[
        .data$fixed_group %in% urps_specialties
      ]) / sum(.data$annual_sling_count),
      certification_gated_pct = 100 * sum(.data$annual_sling_count[
        .data$specialty_group == "URPS"
      ]) / sum(.data$annual_sling_count),
      .by = "puf_year"
    ) |>
    dplyr::arrange(.data$puf_year) |>
    dplyr::rename(year = "puf_year")
}

#' @noRd
choose_certification_years <- function(study_code, replayed_cohort,
                                       date_candidates, published_gated,
                                       max_gap_points = 1, verbose = TRUE) {
  candidate_years <- purrr::map(date_candidates, build_certification_years,
                                verbose = verbose)
  candidate_check <- purrr::imap(candidate_years,
                                 function(year_rows, position) {
    check_row <- tibble::tibble(
      candidate_number = position,
      candidate = basename(date_candidates[position]),
      has_dates = !is.null(year_rows), n_dated = NROW(year_rows),
      worst_gap_points = NA_real_
    )
    if (is.null(year_rows)) {
      return(check_row)
    }
    share_gaps <- calculate_gated_share(study_code, replayed_cohort,
                                        year_rows) |>
      dplyr::inner_join(
        dplyr::rename(published_gated, published_pct =
                        "certification_gated_pct"),
        by = "year", relationship = "one-to-one"
      ) |>
      dplyr::mutate(gap_points = abs(.data$certification_gated_pct -
                                       .data$published_pct))
    assertthat::assert_that(nrow(share_gaps) == nrow(published_gated))
    log_table(share_gaps, paste0("Certification-gated share, roster ",
                                 position), verbose)
    dplyr::mutate(check_row, worst_gap_points = max(share_gaps$gap_points))
  }) |>
    dplyr::bind_rows() |>
    dplyr::mutate(
      passed = dplyr::coalesce(.data$worst_gap_points <= max_gap_points,
                               FALSE),
      chosen = .data$passed &
        dplyr::row_number(.data$worst_gap_points) == 1
    )
  log_table(candidate_check, "Certification dates compared with the paper",
            verbose)
  chosen_years <- NULL
  if (any(candidate_check$chosen)) {
    chosen_years <- candidate_years[[which(candidate_check$chosen)]]
  }
  list(certification_years = chosen_years, candidate_check = candidate_check)
}

#' Find subspecialty certification years that reproduce the paper
#'
#' Each roster is searched for certification dates. The dates are used only if
#' they give the paper's certification-gated share of slings, after the 2018 to
#' 2023 rows are cut where the paper's files stopped. If no roster passes, no
#' file is written, and `run_whole_study()` marks the values that depend on
#' certification dates as "not rerun".
#'
#' @param input_paths Named list of paths from `default_input_paths()`. The
#'   rebuilt files from `prepare_study_inputs()` must exist.
#' @param date_candidates Paths of ABOG rosters that may hold the column
#'   `sub1startdate`. Files without it are listed and passed over.
#' @param published_volume Tibble of the published yearly totals.
#' @param published_gated Tibble with `year` and `certification_gated_pct`, the
#'   published share.
#' @param cut_off_years Years whose published file was cut off partway.
#' @param max_gap_points Largest allowed difference from the published share,
#'   in percentage points.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Tibble with one row per roster: whether it has dates, how far it is
#'   from the paper, and whether it was chosen.
#'
#' @importFrom purrr map imap
#' @importFrom dplyr filter mutate inner_join bind_rows
#' @importFrom readr read_csv write_csv
#' @importFrom assertthat assert_that
#'
#' @examples
#' \dontrun{
#' study_inputs <- default_input_paths()
#' published <- read_annual_specialty_volume(
#'   "inputs/annual_specialty_volume_aug18.csv"
#' )
#' gated <- readr::read_csv("inputs/published_gated_share.csv")
#' # 1. One roster
#' prepare_certification_years(
#'   input_paths = study_inputs,
#'   date_candidates = "canonical_abog_npi_LATEST.csv",
#'   published_volume = published, published_gated = gated,
#'   cut_off_years = 2018:2023, max_gap_points = 1, verbose = TRUE
#' )
#' # 2. Several rosters: the closest one within a point is used
#' prepare_certification_years(
#'   input_paths = study_inputs,
#'   date_candidates = c("abog_july.csv", "abog_august.csv"),
#'   published_volume = published, published_gated = gated,
#'   cut_off_years = 2018:2023, max_gap_points = 1, verbose = TRUE
#' )
#' # 3. Quietly, with a tighter limit, keeping only the verdict
#' prepare_certification_years(
#'   input_paths = study_inputs,
#'   date_candidates = c("abog_july.csv", "abog_august.csv"),
#'   published_volume = published, published_gated = gated,
#'   cut_off_years = 2018:2023, max_gap_points = 0.5, verbose = FALSE
#' )$chosen
#' }
#' @export
prepare_certification_years <- function(input_paths, date_candidates,
                                        published_volume, published_gated,
                                        cut_off_years = 2018:2023,
                                        max_gap_points = 1, verbose = TRUE) {
  check_verbose(verbose)
  check_table(published_gated, c("year", "certification_gated_pct"), "year",
              "Published certification-gated share")
  absent_files <- date_candidates[!file.exists(date_candidates)]
  assertthat::assert_that(
    length(date_candidates) > 0, length(absent_files) == 0,
    msg = paste("Stop. Roster not found:",
                paste(absent_files, collapse = ", "))
  )
  required_paths <- unlist(input_paths[c("cache", "abog", "abu")])
  assertthat::assert_that(
    all(file.exists(required_paths)),
    msg = "Stop. Run run_prepare_inputs.R first."
  )
  purrr::iwalk(date_candidates, function(roster_path, position) {
    log_step("Roster ", position, ": ", roster_path, verbose = verbose)
  })

  # Phase 1: the cohort, cut where the paper's files stopped
  study_code <- load_study_code(input_paths$repo)
  sling_rows <- read_cached_rows(input_paths$cache, verbose) |>
    dplyr::filter(.data$puf_year <= 2023)
  replayed <- classify_cohort(study_code, sling_rows,
                              input_paths)$provider_volume |>
    replay_cut_off(published_volume, cut_off_years, verbose)
  volume_check <- measure_reproduction(replayed$short_volume, published_volume,
                                       "Rebuilt cohort", 2, 3, verbose)
  assertthat::assert_that(
    volume_check$passed,
    msg = "Stop. The rebuilt cohort does not reproduce the published counts."
  )

  # Phase 2: which dates reproduce the paper?
  choice <- choose_certification_years(
    study_code, replayed$short_rows, date_candidates, published_gated,
    max_gap_points, verbose
  )

  # Phase 3: write, only after the proof
  dates_path <- file.path(input_paths$work_folder,
                          "abog_certification_years.csv")
  if (is.null(choice$certification_years)) {
    unlink(dates_path)
    log_step("No roster has dates that reproduce the paper. The whole study ",
             "can still run, without the values that need them",
             verbose = verbose)
  } else {
    readr::write_csv(choice$certification_years, dates_path)
    log_step("Wrote ", dates_path, ", ", nrow(choice$certification_years),
             " physicians", verbose = verbose)
  }
  write_aggregate(choice$candidate_check, "certification_date_check.csv",
                  file.path(input_paths$tables_folder, "checks"), verbose)
  choice$candidate_check
}
