# Adds one CMS year to the study cohort with the study repository's own
# classification code, and writes yearly totals only.

#' @noRd
puf_columns <- c(
  "Rndrng_NPI", "Rndrng_Prvdr_Ent_Cd", "Rndrng_Prvdr_Type",
  "Rndrng_Prvdr_State_Abrvtn", "HCPCS_Cd", "Place_Of_Srvc", "Tot_Benes",
  "Tot_Srvcs", "Avg_Mdcr_Alowd_Amt"
)

#' @noRd
optional_puf_columns <- c("Rndrng_Prvdr_RUCA", "Rndrng_Prvdr_Gndr")

#' @noRd
count_roster <- function(roster_path, roster_name, verbose = TRUE) {
  roster_rows <- readr::read_csv(
    roster_path, col_types = readr::cols(.default = readr::col_character())
  )
  assertthat::assert_that(
    "npi" %in% names(roster_rows), nrow(roster_rows) > 0,
    msg = paste(roster_name, "roster has no npi column or no rows.")
  )
  roster_counts <- tibble::tibble(
    roster = roster_name, n_rows = nrow(roster_rows),
    n_npis = dplyr::n_distinct(roster_rows$npi, na.rm = TRUE)
  )
  log_step(roster_name, " roster: ", roster_counts$n_rows, " rows, ",
           roster_counts$n_npis, " NPIs", verbose = verbose)
  roster_counts
}

#' @noRd
check_update_inputs <- function(input_paths, verbose = TRUE) {
  # runs before anything is downloaded
  purrr::iwalk(input_paths, function(path, input_name) {
    log_step("Input ", input_name, ": ", path, verbose = verbose)
  })
  required_files <- c(
    "ABOG roster" = input_paths$abog, "ABU roster" = input_paths$abu,
    "provider-year cache" = input_paths$cache,
    "study code" = file.path(input_paths$repo, "R", "analyze_sling_patterns.R")
  )
  absent_files <- required_files[!file.exists(required_files)]
  assertthat::assert_that(
    length(absent_files) == 0,
    msg = paste0("Stop. Not found: ",
                 paste(names(absent_files), absent_files, collapse = "; "))
  )
  roster_counts <- dplyr::bind_rows(
    count_roster(input_paths$abog, "ABOG", verbose),
    count_roster(input_paths$abu, "ABU", verbose)
  )
  cached_rows <- read_cached_rows(input_paths$cache, verbose)
  if (!file.exists(input_paths$certyear)) {
    log_step("No certification-year file, so the gated series is skipped",
             verbose = verbose)
  }
  log_step("Check passed: ", nrow(cached_rows), " cached rows",
           verbose = verbose)
  invisible(roster_counts)
}

#' @noRd
read_cached_rows <- function(cache_path, verbose = TRUE) {
  cached_rows <- readRDS(cache_path) |>
    dplyr::ungroup() |>
    dplyr::filter(as.character(.data$HCPCS_Cd) == "57288") |>
    dplyr::select(dplyr::all_of(c(puf_columns, "puf_year")),
                  dplyr::any_of(optional_puf_columns)) |>
    dplyr::mutate(Rndrng_NPI = as.character(.data$Rndrng_NPI),
                  HCPCS_Cd = as.character(.data$HCPCS_Cd),
                  Tot_Srvcs = as.numeric(.data$Tot_Srvcs),
                  Avg_Mdcr_Alowd_Amt = as.numeric(.data$Avg_Mdcr_Alowd_Amt),
                  Rndrng_Prvdr_Ent_Cd =
                    dplyr::coalesce(.data$Rndrng_Prvdr_Ent_Cd, "I"),
                  puf_year = as.integer(.data$puf_year))
  check_table(cached_rows, c("Rndrng_NPI", "puf_year", "Tot_Srvcs"),
              c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"),
              "Provider-year cache")
  log_step("Cache: ", nrow(cached_rows), " rows, years ",
           paste(range(cached_rows$puf_year), collapse = " to "),
           verbose = verbose)
  cached_rows
}

#' @noRd
read_new_year <- function(raw_folder, data_year, procedure_code = "57288",
                          verbose = TRUE) {
  # reads in pieces, so the 3 GB file never sits in memory
  csv_path <- find_puf_file(raw_folder, data_year, verbose)
  keep_procedure <- function(piece, position) {
    dplyr::filter(piece, .data$HCPCS_Cd == procedure_code) |>
      dplyr::select(dplyr::all_of(puf_columns))
  }
  sling_rows <- readr::read_csv_chunked(
    csv_path, callback = readr::DataFrameCallback$new(keep_procedure),
    chunk_size = 250000, progress = FALSE,
    col_types = readr::cols(
      Tot_Benes = readr::col_double(), Tot_Srvcs = readr::col_double(),
      Avg_Mdcr_Alowd_Amt = readr::col_double(),
      .default = readr::col_character()
    )
  ) |>
    dplyr::mutate(puf_year = as.integer(data_year))
  check_table(sling_rows, c("Rndrng_NPI", "puf_year", "Tot_Srvcs"),
              c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"),
              paste("CMS", data_year))
  log_step("CMS ", data_year, ": ", nrow(sling_rows), " rows, ",
           sum(sling_rows$Tot_Srvcs), " services", verbose = verbose)
  sling_rows
}

#' @noRd
load_study_code <- function(repo_path) {
  # the study's files source each other by relative path
  study_code <- new.env(parent = globalenv())
  previous_folder <- setwd(repo_path)
  on.exit(setwd(previous_folder), add = TRUE)
  purrr::walk(
    c("reporting_stats_helpers.R", "analyze_sling_patterns.R",
      "classification_schemes.R", "volume_models.R"),
    function(file_name) {
      sys.source(file.path("R", file_name), envir = study_code)
    }
  )
  study_code
}

#' @noRd
classify_cohort <- function(study_code, puf_rows, input_paths) {
  # every physician type is kept only when it is asked for, see
  # ALL_PHYSICIAN_TYPES_PLAN.md
  keeps_all <- isTRUE(input_paths$keep_all_physicians)
  study_code$analyze_midurethral_sling_patterns(
    if (keeps_all) drop_nonphysicians(puf_rows) else puf_rows,
    year_col = "puf_year", abog_npi_csv = input_paths$abog,
    urps_urology_npi_csv = input_paths$abu,
    other_handling = if (keeps_all) "separate" else "exclude",
    split_urps_pathway = TRUE, verbose = FALSE
  )
}

#' @noRd
write_aggregate <- function(table_rows, file_name, tables_folder,
                            verbose = TRUE) {
  # yearly totals only: refuse anything that looks like a person's identifier
  looks_like_npi <- table_rows |>
    dplyr::mutate(dplyr::across(dplyr::everything(), as.character)) |>
    purrr::map_lgl(function(column) {
      any(stringr::str_detect(column, "^[12]\\d{9}$"), na.rm = TRUE)
    })
  assertthat::assert_that(
    !any(looks_like_npi),
    msg = paste("Refusing to write an NPI in", file_name)
  )
  dir.create(tables_folder, recursive = TRUE, showWarnings = FALSE)
  table_path <- file.path(tables_folder, file_name)
  readr::write_csv(table_rows, table_path)
  log_step("Wrote ", table_path, ", ", nrow(table_rows), " rows",
           verbose = verbose)
  invisible(table_rows)
}

#' @noRd
compare_with_published <- function(rebuilt_volume, published_volume,
                                   max_total_gap_pct = 2,
                                   comparable_years = 2013:2017,
                                   verbose = TRUE) {
  # the files behind the published 2018 to 2023 counts were cut off, so those
  # years are listed but cannot be asked to match. Medicare's own row counts
  # check them instead, in check_against_cms()
  comparison <- rebuilt_volume |>
    dplyr::transmute(
      year = as.integer(.data$Year), specialty = .data$Specialty,
      rebuilt_services = .data$`Total slings`,
      rebuilt_surgeons = .data$`N providers`
    ) |>
    dplyr::inner_join(published_volume, by = c("year", "specialty"),
                      relationship = "one-to-one") |>
    dplyr::mutate(
      services_difference = .data$rebuilt_services - .data$n_services,
      surgeons_difference = .data$rebuilt_surgeons - .data$n_surgeons,
      published_file_was_cut_off = !.data$year %in% comparable_years
    )
  yearly_gap <- comparison |>
    dplyr::summarise(
      gap_pct = 100 * abs(sum(.data$services_difference)) /
        sum(.data$n_services),
      .by = c("year", "published_file_was_cut_off")
    )
  log_table(yearly_gap, "Gap from the published yearly totals", verbose)
  comparable_gaps <- dplyr::filter(yearly_gap,
                                   !.data$published_file_was_cut_off)
  assertthat::assert_that(
    nrow(comparable_gaps) > 0,
    all(comparable_gaps$gap_pct <= max_total_gap_pct),
    msg = paste0("Yearly totals differ from the published ones by more than ",
                 max_total_gap_pct, "%. Stop and check the inputs.")
  )
  comparison
}

#' @noRd
build_gated_share <- function(study_code, cohort_volume, input_paths) {
  calculate_gated_share(study_code, cohort_volume, readr::read_csv(
    input_paths$certyear, show_col_types = FALSE,
    col_types = readr::cols(npi = readr::col_character(),
                            cert_year = readr::col_integer())
  ))
}

#' @noRd
summarise_volume <- function(cohort_volume) {
  cohort_volume |>
    dplyr::summarise(
      `Total slings` = sum(.data$annual_sling_count),
      `N providers` = dplyr::n_distinct(.data$Rndrng_NPI),
      `Median annual volume` = stats::median(.data$annual_sling_count),
      .by = c("puf_year", "specialty_group")
    ) |>
    dplyr::rename(Year = "puf_year", Specialty = "specialty_group") |>
    dplyr::arrange(.data$Year, .data$Specialty)
}

#' @noRd
summarise_concentration <- function(study_code, cohort_volume) {
  dplyr::bind_rows(
    cohort_volume,
    dplyr::mutate(cohort_volume, specialty_group = "All")
  ) |>
    dplyr::summarise(
      `N surgeons` = dplyr::n_distinct(.data$Rndrng_NPI),
      `N procedures` = sum(.data$annual_sling_count),
      `Median (p25-p75)` = paste0(
        stats::median(.data$annual_sling_count), " (",
        stats::quantile(.data$annual_sling_count, 0.25), "-",
        stats::quantile(.data$annual_sling_count, 0.75), ")"
      ),
      Gini = study_code$compute_gini(.data$annual_sling_count),
      HHI = study_code$compute_hhi(.data$annual_sling_count),
      `Top 10%` = study_code$compute_top_pct_share(
        .data$annual_sling_count, 0.10
      ),
      `Top 20%` = study_code$compute_top_pct_share(
        .data$annual_sling_count, 0.20
      ),
      .by = c("puf_year", "specialty_group")
    ) |>
    dplyr::rename(Year = "puf_year", Specialty = "specialty_group") |>
    dplyr::arrange(.data$Year, .data$Specialty)
}

#' @noRd
summarise_table_1 <- function(cohort_volume) {
  summarise_group <- function(volume_rows) {
    dplyr::summarise(
      volume_rows,
      n_physicians = dplyr::n_distinct(.data$Rndrng_NPI),
      n_physician_years = dplyr::n(),
      n_services = sum(.data$annual_sling_count),
      median_volume = stats::median(.data$annual_sling_count),
      p25_volume = stats::quantile(.data$annual_sling_count, 0.25,
                                   names = FALSE),
      p75_volume = stats::quantile(.data$annual_sling_count, 0.75,
                                   names = FALSE),
      .by = "specialty_group"
    )
  }
  summarise_group(cohort_volume)
}

#' @noRd
summarise_participation <- function(cohort_volume) {
  years_by_physician <- cohort_volume |>
    dplyr::summarise(
      n_years = dplyr::n_distinct(.data$puf_year),
      n_groups = dplyr::n_distinct(.data$specialty_group),
      .by = "Rndrng_NPI"
    )
  tibble::tibble(
    n_physicians = nrow(years_by_physician),
    n_single_year = sum(years_by_physician$n_years == 1),
    n_every_year = sum(
      years_by_physician$n_years == dplyr::n_distinct(cohort_volume$puf_year)
    ),
    n_changed_group = sum(years_by_physician$n_groups > 1)
  )
}

#' @noRd
summarise_linkage <- function(roster_path, cohort_npis, roster_name) {
  # tabulates a match-method column where the roster keeps one
  roster_rows <- readr::read_csv(
    roster_path, col_types = readr::cols(.default = readr::col_character())
  ) |>
    dplyr::filter(.data$npi %in% cohort_npis) |>
    dplyr::distinct(.data$npi, .keep_all = TRUE)
  method_column <- names(roster_rows) |>
    stringr::str_subset(
      stringr::regex("match.*(method|type|phase|strategy)|npi_source",
                     ignore_case = TRUE)
    ) |>
    purrr::detect(function(column) dplyr::n_distinct(roster_rows[[column]]) <= 20)
  if (is.null(method_column)) {
    return(tibble::tibble(roster = roster_name, method_column = "none kept",
                          method = NA_character_,
                          n_physicians = nrow(roster_rows)))
  }
  roster_rows |>
    dplyr::count(method = .data[[method_column]], name = "n_physicians") |>
    dplyr::mutate(roster = roster_name, method_column = method_column,
                  .before = 1)
}

#' @noRd
fit_gee_terms <- function(study_code, cohort_volume, label) {
  fitted <- study_code$fit_volume_gee(
    cohort_volume, year_col = "puf_year",
    reference_specialty = "URPS (OB/GYN)", verbose = FALSE
  )
  assertthat::assert_that(!is.null(fitted), msg = "The GEE did not run.")
  dplyr::mutate(fitted$terms, cohort = label, .before = 1)
}

#' @noRd
build_cohort_tables <- function(study_code, all_rows, input_paths,
                                verbose = TRUE) {
  # Classification, with and without likely assistants
  flagged_rows <- flag_likely_assistants(all_rows, 0.25, verbose)
  cohort_volume <- classify_cohort(study_code, all_rows,
                                   input_paths)$provider_volume
  surgeon_volume <- classify_cohort(
    study_code, dplyr::filter(flagged_rows, !.data$is_likely_assistant),
    input_paths
  )$provider_volume
  check_table(cohort_volume, c("Rndrng_NPI", "puf_year", "specialty_group"),
              c("Rndrng_NPI", "puf_year"), "Classified cohort")
  log_step("Cohort: ", dplyr::n_distinct(cohort_volume$Rndrng_NPI),
           " physicians, ", sum(cohort_volume$annual_sling_count),
           " services", verbose = verbose)

  # Yearly totals
  cohort_tables <- list(
    annual_specialty_volume = summarise_volume(cohort_volume),
    annual_concentration = summarise_concentration(study_code, cohort_volume),
    table_1 = summarise_table_1(cohort_volume),
    participation = summarise_participation(cohort_volume),
    biller_types = all_rows |>
      dplyr::group_split(.data$puf_year) |>
      purrr::map(function(year_rows) {
        dplyr::mutate(summarise_biller_types(year_rows, FALSE),
                      year = year_rows$puf_year[1], .before = 1)
      }) |>
      dplyr::bind_rows(),
    biller_totals = summarise_biller_types(all_rows, verbose),
    assistant_sensitivity = flagged_rows |>
      dplyr::filter(.data$is_likely_assistant,
                    .data$Rndrng_NPI %in% cohort_volume$Rndrng_NPI) |>
      dplyr::summarise(n_rows_removed = dplyr::n(),
                       n_services_removed = sum(.data$Tot_Srvcs),
                       .by = "puf_year") |>
      dplyr::rename(year = "puf_year"),
    annual_volume_without_assistants = summarise_volume(surgeon_volume),
    annual_concentration_without_assistants =
      summarise_concentration(study_code, surgeon_volume),
    linkage_methods = dplyr::bind_rows(
      summarise_linkage(input_paths$abog, cohort_volume$Rndrng_NPI, "ABOG"),
      summarise_linkage(input_paths$abu, cohort_volume$Rndrng_NPI, "ABU")
    )
  )
  if (file.exists(input_paths$certyear)) {
    cohort_tables$urps_share_by_scenario <- build_gated_share(
      study_code, cohort_volume, input_paths
    )
  }
  list(cohort_volume = cohort_volume, surgeon_volume = surgeon_volume,
       cohort_tables = cohort_tables)
}

#' Add a CMS year to the study cohort and write yearly totals
#'
#' @param input_paths Named list of paths: `repo`, `cache`, `raw_folder`,
#'   `abog`, `abu`, `certyear`, `work_folder` and `tables_folder`.
#' @param step "trial" (100 clinicians a year, no models) or "full".
#' @param published_volume Tibble of published yearly totals to compare with,
#'   or NULL to skip the comparison. Only 2013 to 2017 must match.
#' @param cms_counts Tibble from `read_cms_counts()`, or NULL to skip the check
#'   that no year's file was cut off.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Named list of tibbles, each also written as a CSV in
#'   `tables_folder` (or its "trial" subfolder).
#'
#' @importFrom purrr iwalk walk map
#' @importFrom dplyr bind_rows filter summarise
#' @importFrom assertthat assert_that
#'
#' @examples
#' \dontrun{
#' study_inputs <- list(
#'   repo = "~/sling-volume-patterns", cache = "data/cache/puf_merged.rds",
#'   raw_folder = "data/raw", abog = "abog.csv", abu = "abu.csv",
#'   certyear = "certyear.csv", work_folder = "work", tables_folder = "tables"
#' )
#' # 1. Smoke test on 100 clinicians a year
#' run_sling_update(
#'   input_paths = study_inputs, step = "trial", published_volume = NULL,
#'   cms_counts = NULL, verbose = TRUE
#' )
#' # 2. Full run, compared with the published totals
#' run_sling_update(
#'   input_paths = study_inputs, step = "full",
#'   published_volume = read_annual_specialty_volume("published.csv"),
#'   cms_counts = read_cms_counts("cms_sling_row_counts.csv"), verbose = TRUE
#' )
#' # 3. Full run without the log, keeping one table
#' run_sling_update(
#'   input_paths = study_inputs, step = "full", published_volume = NULL,
#'   cms_counts = NULL, verbose = FALSE
#' )$urps_share_by_scenario
#' }
#' @export
run_sling_update <- function(input_paths, step = c("trial", "full"),
                             published_volume = NULL, cms_counts = NULL,
                             verbose = TRUE) {
  step <- match.arg(step)
  check_verbose(verbose)
  check_update_inputs(input_paths, verbose)
  study_code <- load_study_code(input_paths$repo)

  # Phase 1: rows. The filtered 2024 rows are kept so the big file is read once
  dir.create(input_paths$work_folder, recursive = TRUE, showWarnings = FALSE)
  new_year_cache <- file.path(input_paths$work_folder, "puf_2024_57288.rds")
  if (!file.exists(new_year_cache)) {
    saveRDS(read_new_year(input_paths$raw_folder, 2024, "57288", verbose),
            new_year_cache)
    log_step("Wrote ", new_year_cache, verbose = verbose)
  }
  all_rows <- dplyr::bind_rows(
    dplyr::filter(read_cached_rows(input_paths$cache, verbose),
                  .data$puf_year < 2024),
    readRDS(new_year_cache)
  )
  if (!is.null(cms_counts)) {
    check_against_cms(all_rows, cms_counts, verbose)
  }
  if (step == "trial") {
    all_rows <- dplyr::slice_head(all_rows, n = 100, by = "puf_year")
  }
  check_table(all_rows, c("Rndrng_NPI", "puf_year", "Tot_Srvcs"),
              c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"), "Combined rows")
  log_step("Combined: ", nrow(all_rows), " rows", verbose = verbose)

  # Phases 2 and 3: classification and yearly totals
  cohort <- build_cohort_tables(study_code, all_rows, input_paths, verbose)
  update_tables <- cohort$cohort_tables

  # Phase 4: comparison with the published cohort, then models
  if (step == "full" && !is.null(published_volume)) {
    update_tables$comparison_with_published <- compare_with_published(
      update_tables$annual_specialty_volume, published_volume, 2,
      2013:2017, verbose
    )
  }
  if (step == "full") {
    update_tables$gee_estimates <- dplyr::bind_rows(
      fit_gee_terms(study_code, cohort$cohort_volume, "2013 to 2024"),
      fit_gee_terms(study_code, cohort$surgeon_volume,
                    "2013 to 2024, without likely assistants"),
      fit_gee_terms(study_code,
                    dplyr::filter(cohort$cohort_volume,
                                  .data$puf_year <= 2023),
                    "2013 to 2023")
    )
  }

  # Phase 5: write
  tables_folder <- if (step == "trial") {
    file.path(input_paths$tables_folder, "trial")
  } else {
    input_paths$tables_folder
  }
  purrr::iwalk(update_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the ", step, " step", verbose = verbose)
  update_tables
}
