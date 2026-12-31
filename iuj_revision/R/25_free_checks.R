# Runs the checks of FREE_CHECKS_PLAN.md on the study's own files.

#' @noRd
write_private <- function(private_rows, file_name, private_folder,
                          overwrite = TRUE, verbose = TRUE) {
  dir.create(private_folder, recursive = TRUE, showWarnings = FALSE)
  private_path <- file.path(private_folder, file_name)
  assertthat::assert_that(
    overwrite || !file.exists(private_path),
    msg = paste("Stop. Already there, and may be filled in:", private_path)
  )
  readr::write_csv(private_rows, private_path, na = "")
  log_step("Wrote ", private_path, ", which stays on this computer",
           verbose = verbose)
  invisible(private_path)
}

#' @noRd
load_patient_rows <- function(input_paths, known_totals, verbose = TRUE) {
  sling_rows <- read_cached_rows(input_paths$cache, verbose) |>
    dplyr::filter(.data$puf_year <= 2023) |>
    dplyr::mutate(Tot_Benes = as.numeric(.data$Tot_Benes))
  cohort_volume <- classify_cohort(load_study_code(input_paths$repo),
                                   sling_rows, input_paths)$provider_volume
  build_patient_rows(sling_rows, cohort_volume, known_totals, verbose)
}

#' @noRd
sum_physician_years <- function(patient_rows) {
  dplyr::summarise(patient_rows, n_services = sum(.data$n_services),
                   .by = c("Rndrng_NPI", "puf_year", "specialty_group"))
}

#' @noRd
build_split_tables <- function(volume_rows, dated, n_resamples, seed,
                               verbose = TRUE) {
  versions <- list(
    `2013 against 2023` = list(volume_rows, 2013, 2023),
    `2013 and 2014 against 2022 and 2023` =
      list(volume_rows, 2013:2014, 2022:2023),
    `2014 against 2023, certified only from the certificate's year` =
      list(dated$volume_rows, 2014, 2023)
  )
  if (!dated$date_check$can_be_read) {
    log_step("Too few certification dates, so the dated version is left out",
             verbose = verbose)
    versions <- versions[1:2]
  }
  split_versions <- function(cell_columns) {
    purrr::map(versions, function(version) {
      split_rise_by(version[[1]], version[[2]], version[[3]], cell_columns,
                    n_resamples, seed, verbose)
    })
  }
  by_group_and_part <- split_versions(c("surgeon_group", "part"))
  list(
    rise_sources = purrr::map(by_group_and_part, hide_split_counts) |>
      dplyr::bind_rows(.id = "version"),
    rise_sources_by_part = split_versions("part") |>
      dplyr::bind_rows(.id = "version") |>
      dplyr::select(-"n_physicians"),
    rise_sources_by_group = split_versions("surgeon_group") |>
      dplyr::bind_rows(.id = "version") |>
      dplyr::select(-"n_physicians"),
    rise_reading = purrr::map(by_group_and_part, function(sources) {
      tibble::tibble(reading = read_split(sources))
    }) |>
      dplyr::bind_rows(.id = "version"),
    certification_dates = dated$date_check
  )
}

#' Run the three free checks of the sling study
#'
#' Check 1 asks whether Medicare's 11-patient cut-off could create the rise in
#' the urogynecologist proportion by itself. Check 2 splits the rise into its
#' sources. Check 3 draws the physicians to look up by hand and scores the
#' look-ups. Only group totals are written to the tables folder. Sheets with
#' names stay in the private folder.
#'
#' @param input_paths Named list of paths from `default_input_paths()`.
#' @param roster_paths Paths of ABOG rosters that may hold certification dates.
#'   Used by "trial" and "full". They give dates only.
#' @param step "trial" (200 physicians and 50 resamples), "full", "sample"
#'   (writes the blank sheets) or "score" (reads the filled-in sheets).
#' @param ascertainment_path Table with yearly national sling patients and
#'   women with fee-for-service Part B.
#' @param nppes_path Path to the unzipped `npidata_pfile_*.csv`, for "sample".
#' @param known_totals Physicians and services already reported. The run stops
#'   if it finds others.
#' @param known_rise The reported rise in percentage points, to one decimal.
#' @param n_resamples Resamples in the full step, and draws in "score".
#' @param seed Random seed.
#' @param verbose `TRUE` logs inputs, steps, tables and file paths.
#'
#' @return Named list of the tables written, invisibly for "sample".
#'
#' @importFrom assertthat assert_that is.count
#' @importFrom dplyr filter mutate summarise bind_rows
#' @importFrom purrr map iwalk
#' @importFrom readr read_csv write_csv
#'
#' @examples
#' \dontrun{
#' study_paths <- default_input_paths()
#' national_path <- "tables/table_s1_ascertainment_by_year.csv"
#' # Example 1: checks 1 and 2 on a small trial
#' run_free_checks(
#'   input_paths = study_paths, roster_paths = "abog_with_dates.csv",
#'   step = "trial", ascertainment_path = national_path,
#'   nppes_path = NA_character_, known_totals = c(1507, 139296),
#'   known_rise = 16.4, n_resamples = 1000, seed = 57288, verbose = TRUE
#' )
#' # Example 2: the full run, keeping one table
#' run_free_checks(
#'   input_paths = study_paths, roster_paths = "abog_with_dates.csv",
#'   step = "full", ascertainment_path = national_path,
#'   nppes_path = NA_character_, known_totals = c(1507, 139296),
#'   known_rise = 16.4, n_resamples = 1000, seed = 57288, verbose = TRUE
#' )$rise_sources
#' # Example 3: the blank sheets for the two people who do the look-ups
#' run_free_checks(
#'   input_paths = study_paths, roster_paths = character(), step = "sample",
#'   ascertainment_path = national_path,
#'   nppes_path = "npidata_pfile_20050523-20261213.csv",
#'   known_totals = c(1507, 139296), known_rise = 16.4, n_resamples = 1000,
#'   seed = 57288, verbose = TRUE
#' )
#' }
#' @export
run_free_checks <- function(input_paths, roster_paths = character(),
                            step = c("trial", "full", "sample", "score"),
                            ascertainment_path =
                              "tables/table_s1_ascertainment_by_year.csv",
                            nppes_path = NA_character_,
                            known_totals = c(1507, 139296), known_rise = 16.4,
                            n_resamples = 1000, seed = 57288, verbose = TRUE) {
  step <- match.arg(step)
  check_verbose(verbose)
  assertthat::assert_that(is.list(input_paths), is.character(roster_paths),
                          assertthat::is.count(n_resamples))
  log_step("Inputs: step ", step, ", cache ", input_paths$cache,
           ", study code ", input_paths$repo, ", ", length(roster_paths),
           " rosters", verbose = verbose)
  private_folder <- file.path(input_paths$work_folder, "hand_check")
  patient_rows <- load_patient_rows(input_paths, known_totals, verbose)
  volume_rows <- sum_physician_years(patient_rows)

  if (step == "sample") {
    drawn <- make_hand_check_files(volume_rows, nppes_path, private_folder,
                                   seed, verbose)
    return(invisible(drawn))
  }
  if (step == "score") {
    check_tables <- score_hand_check_files(volume_rows, private_folder,
                                           n_resamples, seed, verbose)
  } else {
    if (step == "trial") {
      set.seed(seed)
      few_people <- sample(unique(patient_rows$Rndrng_NPI),
                           min(200, dplyr::n_distinct(patient_rows$Rndrng_NPI)))
      patient_rows <- dplyr::filter(patient_rows,
                                    .data$Rndrng_NPI %in% few_people)
      volume_rows <- sum_physician_years(patient_rows)
      n_resamples <- min(50, n_resamples)
    }
    # Check 1
    cut_off <- check_cut_off(
      patient_rows, read_national_losses(ascertainment_path, 2013, 2023,
                                         verbose),
      2013, 2023, n_resamples, seed, verbose
    )
    assertthat::assert_that(
      step == "trial" ||
        round(cut_off$rise$observed_rise[1], 1) == known_rise,
      msg = paste0("Stop. The rise is ", cut_off$rise$observed_rise[1],
                   " points, not the ", known_rise, " already reported.")
    )
    # Check 2
    board_ids <- unique(volume_rows$Rndrng_NPI[
      volume_rows$specialty_group == four_group_specialties[1]
    ])
    dated <- apply_certification_dates(
      volume_rows, pick_certification_years(roster_paths, board_ids, verbose),
      90, verbose
    )
    check_tables <- c(
      list(cut_off_rise = cut_off$rise,
           cut_off_needed_loss = cut_off$needed_loss,
           cut_off_reading = tibble::tibble(reading = cut_off$reading)),
      build_split_tables(volume_rows, dated, n_resamples, seed, verbose)
    )
  }
  tables_folder <- file.path(input_paths$tables_folder, "free_checks",
                             if (step == "trial") "trial" else "")
  purrr::iwalk(check_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the ", step, " step", verbose = verbose)
  check_tables
}

#' @noRd
make_hand_check_files <- function(volume_rows, nppes_path, private_folder,
                                  seed, verbose = TRUE) {
  assertthat::assert_that(
    assertthat::is.string(nppes_path), !is.na(nppes_path),
    msg = "Set MEDICAID_NPPES to the npidata_pfile CSV"
  )
  answer_key <- pick_hand_check_sample(volume_rows, 25, seed)
  drawn <- draw_hand_check(
    volume_rows, read_provider_names(nppes_path, answer_key$npi, verbose), 25,
    seed
  )
  purrr::iwalk(drawn, function(sheet, sheet_name) {
    # never write over a sheet that someone has started to fill in
    write_private(sheet, paste0(sheet_name, ".csv"), private_folder, FALSE,
                  verbose)
  })
  drawn
}

#' @noRd
score_hand_check_files <- function(volume_rows, private_folder, n_draws, seed,
                                   verbose = TRUE) {
  read_private <- function(file_name) {
    private_path <- file.path(private_folder, file_name)
    assertthat::assert_that(file.exists(private_path),
                            msg = paste("Stop. Not found:", private_path))
    readr::read_csv(private_path, show_col_types = FALSE,
                    col_types = readr::cols(
                      .default = readr::col_character(),
                      record_id = readr::col_integer()
                    ))
  }
  joint_path <- file.path(private_folder, "joint_answers.csv")
  scored <- score_hand_check(
    read_private("reviewer_1.csv"), read_private("reviewer_2.csv"),
    if (file.exists(joint_path)) read_private("joint_answers.csv"),
    read_private("answer_key.csv"), volume_rows, 2013, 2023, n_draws, seed,
    verbose
  )
  stats::setNames(scored, paste0("hand_check_", names(scored)))
}
