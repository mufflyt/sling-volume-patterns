# Reruns the whole 2013 to 2023 study on the rebuilt sling file, with the study
# repository's own code, and writes yearly totals and model estimates only.

#' @noRd
flatten_study_values <- function(study_values) {
  value_list <- unlist(purrr::map(purrr::compact(study_values), as.list),
                       use.names = TRUE)
  name_list <- purrr::imap(purrr::compact(study_values),
                           function(value, value_name) {
    if (is.list(value)) {
      paste0(value_name, ".", names(value))
    } else if (length(value) > 1) {
      paste0(value_name, ".", seq_along(value))
    } else {
      value_name
    }
  })
  tibble::tibble(value_name = unlist(name_list, use.names = FALSE),
                 value = as.character(unname(value_list)))
}

#' @noRd
copy_study_code <- function(repo_path, keep_all_physicians = FALSE) {
  # the study reads its two cohort options through the config package and falls
  # back to other values when that package is absent. A copy with the options
  # written in cannot do that, and leaves the study's folder untouched
  config_lines <- readLines(file.path(repo_path, "config.yml"))
  assertthat::assert_that(
    any(stringr::str_detect(config_lines, '^\\s*other_handling: "exclude"')),
    any(stringr::str_detect(config_lines, "^\\s*split_urps_pathway: yes")),
    msg = "Stop. The study's cohort options are not the published ones."
  )
  code_copy <- tempfile("study_code")
  dir.create(file.path(code_copy, "R"), recursive = TRUE)
  file.copy(list.files(file.path(repo_path, "R"), full.names = TRUE),
            file.path(code_copy, "R"))
  # sourced last by compute_manuscript_values()
  cat("\nclassification_opts <- function() {\n",
      "  list(other_handling = \"",
      if (keep_all_physicians) "separate" else "exclude",
      "\", split_urps_pathway = TRUE)\n}\n", sep = "",
      file = file.path(code_copy, "R", "manuscript_sections.R"), append = TRUE)
  code_copy
}

#' @noRd
compute_study_values <- function(input_paths, sling_rows, verbose = TRUE) {
  keeps_all <- isTRUE(input_paths$keep_all_physicians)
  code_copy <- copy_study_code(input_paths$repo, keeps_all)
  on.exit(unlink(code_copy, recursive = TRUE), add = TRUE)
  rows_path <- file.path(input_paths$work_folder, "puf_whole_study.rds")
  saveRDS(if (keeps_all) drop_nonphysicians(sling_rows) else sling_rows,
          rows_path)
  log_step("Study rows for the manuscript code: ", rows_path,
           verbose = verbose)
  has_dates <- file.exists(input_paths$certyear)
  dates_path <- input_paths$certyear
  if (!has_dates) {
    # the study's code needs a file, so it gets one with no physicians in it.
    # The values that depend on it are then blanked, never reported
    dates_path <- tempfile("no_dates", fileext = ".csv")
    writeLines("npi,subspecialty,cert_year", dates_path)
    on.exit(unlink(dates_path), add = TRUE)
  }
  study_paths <- purrr::map(
    list(rows = rows_path, abog = input_paths$abog, abu = input_paths$abu,
         certyear = dates_path,
         denominator = file.path(input_paths$repo, "data", "denominator",
                                 "female_ffs_denominator.csv")),
    normalizePath
  )
  study_env <- new.env(parent = globalenv())
  sys.source(file.path(code_copy, "R", "compute_manuscript_values.R"),
             envir = study_env)
  # the study's files source each other by relative path
  previous_folder <- setwd(code_copy)
  on.exit(setwd(previous_folder), add = TRUE, after = FALSE)
  study_results <- study_env$compute_manuscript_values(
    puf_classified_path = study_paths$rows, abog_csv = study_paths$abog,
    abu_csv = study_paths$abu, certyear_csv = study_paths$certyear,
    denom_csv = study_paths$denominator, exclude_years = integer(0),
    r_dir = "R"
  )
  if (!has_dates) {
    study_results <- blank_dated_values(study_results, verbose)
  }
  study_results
}

#' @noRd
blank_dated_values <- function(study_results, verbose = TRUE) {
  dated_names <- stringr::str_subset(names(study_results$v), "^ct_")
  gated_rows <- stringr::str_detect(study_results$tab$t4$Analysis,
                                    "Certification-gated")
  assertthat::assert_that(
    length(dated_names) == 6, sum(gated_rows) == 2,
    msg = "Stop. The study's certification values are not where expected."
  )
  study_results$v[dated_names] <- "not rerun"
  study_results$tab$t4[gated_rows, -1] <- "not rerun"
  log_step("No certification dates, so not rerun: ",
           paste(dated_names, collapse = ", "), verbose = verbose)
  study_results
}

#' Rerun the whole 2013 to 2023 sling study on complete Medicare files
#'
#' The sling rows must equal Medicare's own row count in every year. The study
#' repository's code then rebuilds the cohort, the yearly tables and every value
#' and table in the manuscript. Its folder is read and never changed. Without a
#' certification-year file, the values that depend on certification dates are
#' written as "not rerun" and everything else is unaffected.
#'
#' @param input_paths Named list of paths from `default_input_paths()`.
#' @param step "trial" (100 clinicians a year, no models) or "full".
#' @param published_volume Tibble of published yearly totals, or NULL. Only 2013
#'   to 2017 must match, because the later published files were cut off.
#' @param cms_counts Tibble from `read_cms_counts()`.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Named list of tibbles, each also written as a CSV in the
#'   `whole_study` folder inside `tables_folder`.
#'
#' @importFrom dplyr filter slice_head bind_rows
#' @importFrom purrr iwalk map compact imap
#' @importFrom assertthat assert_that
#'
#' @examples
#' \dontrun{
#' study_inputs <- default_input_paths()
#' medicare_counts <- read_cms_counts("inputs/cms_sling_row_counts.csv")
#' published <- read_annual_specialty_volume(
#'   "inputs/annual_specialty_volume_aug18.csv"
#' )
#' # 1. Smoke test on 100 clinicians a year
#' run_whole_study(
#'   input_paths = study_inputs, step = "trial", published_volume = NULL,
#'   cms_counts = medicare_counts, verbose = TRUE
#' )$annual_specialty_volume
#' # 2. The whole study, compared with the published yearly totals
#' run_whole_study(
#'   input_paths = study_inputs, step = "full", published_volume = published,
#'   cms_counts = medicare_counts, verbose = TRUE
#' )$comparison_with_published
#' # 3. Quietly, keeping the values quoted in the manuscript
#' run_whole_study(
#'   input_paths = study_inputs, step = "full", published_volume = NULL,
#'   cms_counts = medicare_counts, verbose = FALSE
#' )$manuscript_values
#' }
#' @export
run_whole_study <- function(input_paths, step = c("trial", "full"),
                            published_volume = NULL, cms_counts,
                            verbose = TRUE) {
  step <- match.arg(step)
  check_verbose(verbose)
  check_update_inputs(input_paths[c("repo", "cache", "abog", "abu",
                                    "certyear")], verbose)
  dir.create(input_paths$work_folder, recursive = TRUE, showWarnings = FALSE)

  # Phase 1: complete rows only
  sling_rows <- read_cached_rows(input_paths$cache, verbose) |>
    dplyr::filter(.data$puf_year <= 2023)
  assertthat::assert_that(setequal(sling_rows$puf_year, 2013:2023),
                          msg = "Stop. A study year is missing.")
  check_against_cms(sling_rows, cms_counts, verbose)
  if (step == "trial") {
    sling_rows <- dplyr::slice_head(sling_rows, n = 100, by = "puf_year")
  }

  # Phase 2: cohort and yearly tables
  study_code <- load_study_code(input_paths$repo)
  cohort <- build_cohort_tables(study_code, sling_rows, input_paths, verbose)
  study_tables <- cohort$cohort_tables
  if (step == "full" && !is.null(published_volume)) {
    study_tables$comparison_with_published <- compare_with_published(
      study_tables$annual_specialty_volume, published_volume, 2, 2013:2017,
      verbose
    )
  }

  # Phase 3: models, then every value and table in the manuscript
  if (step == "full") {
    study_tables$gee_estimates <- dplyr::bind_rows(
      fit_gee_terms(study_code, cohort$cohort_volume, "2013 to 2023"),
      fit_gee_terms(study_code, cohort$surgeon_volume,
                    "2013 to 2023, without likely assistants")
    )
    study_results <- compute_study_values(input_paths, sling_rows, verbose)
    assertthat::assert_that(
      study_results$v$analytic_procs ==
        sum(cohort$cohort_volume$annual_sling_count),
      study_results$v$analytic_physicians ==
        dplyr::n_distinct(cohort$cohort_volume$Rndrng_NPI),
      msg = "Stop. The manuscript code and the yearly tables disagree."
    )
    study_tables$manuscript_values <- flatten_study_values(study_results$v)
    log_step("Manuscript values: ", nrow(study_tables$manuscript_values),
             verbose = verbose)
    study_tables <- c(study_tables, stats::setNames(
      purrr::map(study_results$tab, tibble::as_tibble),
      paste0("manuscript_", names(study_results$tab))
    ))
  }

  # Phase 4: write
  tables_folder <- file.path(input_paths$tables_folder, "whole_study")
  if (step == "trial") {
    tables_folder <- file.path(tables_folder, "trial")
  }
  purrr::iwalk(study_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the whole study, ", step, " step", verbose = verbose)
  study_tables
}
