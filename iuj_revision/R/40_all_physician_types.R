# Every physician type that did a sling. Read ALL_PHYSICIAN_TYPES_PLAN.md first.

added_kinds <- c("Same doctor, another year", "Board list", "Other physicians",
                 "Paid as an assistant")
other_physician_type <- "Other physician"
in_paper_kind <- "On the urology list, already in the paper"
assistant_type <- "Assistant claim by another physician"
other_group <- "Other/uncertain"

# ---- Which specialty an added row belongs to ----

#' @noRd
is_known_type <- function(listed_type) {
  stringr::str_detect(dplyr::coalesce(listed_type, ""), physician_type_pattern)
}

#' @noRd
find_nearest_type <- function(missed_years, known_types) {
  # with two years equally near, the earlier one; then the sling file's own row
  missed_years |>
    dplyr::inner_join(known_types, by = "Rndrng_NPI",
                      relationship = "many-to-many") |>
    dplyr::arrange(abs(.data$year - .data$puf_year), .data$year,
                   .data$source_order) |>
    dplyr::distinct(.data$Rndrng_NPI, .data$puf_year, .keep_all = TRUE) |>
    dplyr::select("Rndrng_NPI", "puf_year", own_type = "listed_type")
}

#' @noRd
settle_physician_types <- function(sling_rows, provider_types, obgyn_ids,
                                   urology_ids, verbose = TRUE) {
  if (nrow(provider_types) > 0) {
    check_table(provider_types, c("Rndrng_NPI", "year", "listed_type"),
                c("Rndrng_NPI", "year"), "Types by provider")
  }
  flagged_rows <- sling_rows |>
    dplyr::mutate(Rndrng_Prvdr_Type = dplyr::coalesce(
      .data$Rndrng_Prvdr_Type, "No type listed"
    )) |>
    flag_likely_assistants(0.25, verbose) |>
    dplyr::mutate(
      first_listed_type = .data$Rndrng_Prvdr_Type,
      on_urology_list = .data$Rndrng_NPI %in% urology_ids,
      is_missed = .data$Rndrng_Prvdr_Ent_Cd == "I" & !.data$on_urology_list &
        !is_known_type(.data$first_listed_type) &
        !is_nonphysician(.data$first_listed_type)
    )
  known_types <- dplyr::bind_rows(
    dplyr::transmute(flagged_rows, .data$Rndrng_NPI, year = .data$puf_year,
                     listed_type = .data$first_listed_type, source_order = 1),
    dplyr::mutate(provider_types, source_order = 2)
  ) |>
    dplyr::filter(is_known_type(.data$listed_type))
  nearest_types <- flagged_rows |>
    dplyr::filter(.data$is_missed) |>
    dplyr::distinct(.data$Rndrng_NPI, .data$puf_year) |>
    find_nearest_type(known_types)
  settled_rows <- flagged_rows |>
    dplyr::left_join(nearest_types, by = c("Rndrng_NPI", "puf_year"),
                     relationship = "many-to-one") |>
    dplyr::mutate(
      placed_by = dplyr::case_when(
        .data$Rndrng_Prvdr_Ent_Cd != "I" ~ "Organization",
        is_known_type(.data$first_listed_type) ~ "Listed by Medicare",
        # the study's code already counts this list, whatever Medicare says
        .data$on_urology_list ~ in_paper_kind,
        !.data$is_missed ~ "Not a physician",
        !is.na(.data$own_type) ~ added_kinds[1],
        .data$Rndrng_NPI %in% obgyn_ids ~ added_kinds[2],
        .data$is_likely_assistant ~ added_kinds[4],
        TRUE ~ added_kinds[3]
      ),
      Rndrng_Prvdr_Type = dplyr::case_when(
        .data$placed_by == added_kinds[1] ~ .data$own_type,
        .data$placed_by == added_kinds[2] ~ "Obstetrics & Gynecology",
        .data$placed_by == in_paper_kind ~ "Urology",
        .data$placed_by == added_kinds[3] ~ other_physician_type,
        .data$placed_by == added_kinds[4] ~ assistant_type,
        TRUE ~ .data$first_listed_type
      )
    ) |>
    dplyr::select(dplyr::all_of(names(sling_rows)), "first_listed_type",
                  "placed_by")
  assertthat::assert_that(
    nrow(settled_rows) == nrow(sling_rows),
    identical(settled_rows$Rndrng_NPI, sling_rows$Rndrng_NPI),
    sum(settled_rows$Tot_Srvcs) == sum(sling_rows$Tot_Srvcs),
    msg = "Stop. A sling row was lost or added."
  )
  log_step("Types settled for ", nrow(settled_rows), " rows, ",
           dplyr::n_distinct(settled_rows$Rndrng_NPI), " billers",
           verbose = verbose)
  settled_rows
}

# ---- Counts ----

#' @noRd
count_added_rows <- function(settled_rows, ...) {
  # a group of 1 to 10 physicians is hidden together with its slings
  settled_rows |>
    dplyr::filter(.data$placed_by %in% added_kinds) |>
    dplyr::summarise(n_physicians = dplyr::n_distinct(.data$Rndrng_NPI),
                     n_slings = sum(.data$Tot_Srvcs),
                     .by = dplyr::all_of(c(...))) |>
    dplyr::arrange(dplyr::desc(.data$n_physicians)) |>
    dplyr::mutate(
      physicians = dplyr::if_else(.data$n_physicians < 11, "<11",
                                  as.character(.data$n_physicians)),
      slings = dplyr::if_else(.data$n_physicians < 11, "hidden",
                              as.character(.data$n_slings))
    ) |>
    dplyr::select(-"n_physicians", -"n_slings")
}

#' @noRd
name_groups <- function(specialty_group) {
  dplyr::case_when(
    specialty_group %in% urps_specialties ~ "Urogynecologists",
    specialty_group == "Urology" ~ "General urologists",
    specialty_group == other_group ~ "Other physicians",
    TRUE ~ "General OB/GYNs"
  )
}

#' @noRd
build_study_rows <- function(input_paths, verbose = TRUE) {
  # the main cohort keeps likely assistants and the follow-up leaves them out,
  # as in the paper
  sling_rows <- read_cached_rows(input_paths$cache, verbose) |>
    dplyr::filter(.data$puf_year <= 2023)
  list(
    cohort_volume = classify_cohort(load_study_code(input_paths$repo),
                                    sling_rows, input_paths)$provider_volume,
    followed_rows = define_traced_groups(
      build_generalist_cohort(input_paths, verbose)$cohort_volume,
      2013:2014, 2022:2023, verbose
    )
  )
}

#' @noRd
count_study <- function(study_rows) {
  volume_rows <- study_rows$cohort_volume
  is_generalist <- !study_rows$followed_rows$is_urogynecologist
  share_in <- function(data_year) {
    in_year <- volume_rows$puf_year == data_year
    100 * sum(volume_rows$annual_sling_count[
      in_year & volume_rows$specialty_group %in% urps_specialties
    ]) / sum(volume_rows$annual_sling_count[in_year])
  }
  list(
    physicians = dplyr::n_distinct(volume_rows$Rndrng_NPI),
    slings = sum(volume_rows$annual_sling_count),
    share_2013 = share_in(2013), share_2023 = share_in(2023),
    rise = share_in(2023) - share_in(2013),
    generalists = sum(is_generalist),
    observed_again = sum(study_rows$followed_rows$kept_visible[is_generalist]),
    urogynecologists = sum(!is_generalist),
    urogynecologists_again = sum(
      study_rows$followed_rows$kept_visible[!is_generalist]
    )
  )
}

#' @noRd
compare_studies <- function(paper_counts, every_counts) {
  measure_names <- c(
    physicians = "Physicians", slings = "Slings",
    share_2013 = "Urogynecologists' proportion in 2013, %",
    share_2023 = "Urogynecologists' proportion in 2023, %",
    rise = "Rise, points", generalists = "Generalists followed",
    observed_again = "Generalists observed again",
    urogynecologists = "Urogynecologists followed",
    urogynecologists_again = "Urogynecologists observed again"
  )
  tibble::tibble(
    measure = unname(measure_names),
    paper = purrr::map_dbl(names(measure_names), \(name) paper_counts[[name]]),
    every_type = purrr::map_dbl(names(measure_names),
                                \(name) every_counts[[name]]),
    change = .data$every_type - .data$paper
  )
}

#' @noRd
count_by_year <- function(cohort_volume) {
  cohort_volume |>
    dplyr::summarise(
      physicians = dplyr::n_distinct(.data$Rndrng_NPI),
      slings = sum(.data$annual_sling_count),
      pct_urogynecologists = 100 * sum(.data$annual_sling_count[
        .data$specialty_group %in% urps_specialties
      ]) / sum(.data$annual_sling_count),
      .by = "puf_year"
    ) |>
    dplyr::arrange(.data$puf_year)
}

#' @noRd
stop_on_other_study <- function(paper_counts, known_counts, verbose = TRUE) {
  compared_names <- c("physicians", "slings", "generalists", "observed_again")
  found <- unlist(paper_counts[compared_names])
  wanted <- unlist(known_counts[compared_names])
  assertthat::assert_that(
    length(wanted) == length(compared_names), all(found == wanted),
    msg = paste0("Stop. The paper's files give ",
                 paste(compared_names, found, collapse = ", "), ", not ",
                 paste(wanted, collapse = ", "), " already reported.")
  )
  log_step("The paper's own numbers came back", verbose = verbose)
  invisible(paper_counts)
}

# ---- Files ----

#' @noRd
name_new_paths <- function(input_paths) {
  # the same inputs, but another sling file, work folder and tables folder
  new_paths <- input_paths
  new_paths$work_folder <- file.path(input_paths$work_folder,
                                     "all_physician_types")
  new_paths$cache <- file.path(new_paths$work_folder, "puf_merged.rds")
  new_paths$tables_folder <- file.path(input_paths$tables_folder,
                                       "all_physician_types")
  new_paths$keep_all_physicians <- TRUE
  new_paths
}

#' @noRd
name_2024_file <- function(paths) {
  file.path(paths$work_folder, "puf_2024_57288.rds")
}

#' @noRd
read_types_by_provider <- function(database_path, physician_ids, years,
                                   verbose = TRUE) {
  connection <- open_medicare_database(database_path)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  read_provider_types(connection, physician_ids, years, verbose)
}

#' @noRd
read_provider_types <- function(connection, physician_ids, years,
                                verbose = TRUE) {
  find_year_tables(connection, "part_b", years) |>
    purrr::pmap(function(table_name, year) {
      yearly_rows <- read_doctor_columns(connection, table_name,
                                         "Rndrng_Prvdr_Type", physician_ids)
      log_step(table_name, ": ", nrow(yearly_rows), " of ",
               length(physician_ids), " physicians", verbose = verbose)
      dplyr::transmute(yearly_rows, .data$Rndrng_NPI, year = as.integer(year),
                       listed_type = .data$Rndrng_Prvdr_Type)
    }) |>
    dplyr::bind_rows()
}

#' @noRd
make_new_sling_files <- function(input_paths, new_paths, verbose = TRUE) {
  paper_rows <- dplyr::filter(read_cached_rows(input_paths$cache, verbose),
                              .data$puf_year <= 2023)
  has_2024 <- file.exists(name_2024_file(input_paths))
  all_rows <- paper_rows
  if (has_2024) {
    all_rows <- dplyr::bind_rows(
      paper_rows,
      dplyr::mutate(readRDS(name_2024_file(input_paths)), Rndrng_Prvdr_Ent_Cd =
                      dplyr::coalesce(.data$Rndrng_Prvdr_Ent_Cd, "I"))
    )
  }
  missed_ids <- all_rows |>
    dplyr::filter(.data$Rndrng_Prvdr_Ent_Cd == "I",
                  !is_known_type(.data$Rndrng_Prvdr_Type),
                  !is_nonphysician(.data$Rndrng_Prvdr_Type)) |>
    dplyr::pull("Rndrng_NPI") |>
    unique()
  assertthat::assert_that(length(missed_ids) > 0,
                          msg = "No physician was left out.")
  study_code <- load_study_code(input_paths$repo)
  settled_rows <- settle_physician_types(
    all_rows,
    read_types_by_provider(input_paths$medicare_database, missed_ids,
                           2013:2023, verbose),
    study_code$load_abog_subspecialty_lookup(input_paths$abog)$abog_npi,
    study_code$load_urps_urology_npi_list(input_paths$abu), verbose
  )
  dir.create(new_paths$work_folder, recursive = TRUE, showWarnings = FALSE)
  save_rows <- function(kept_rows, file_path) {
    saveRDS(dplyr::select(kept_rows, -"first_listed_type", -"placed_by"),
            file_path)
    log_step("Wrote ", file_path, ", stays on this computer",
             verbose = verbose)
  }
  save_rows(dplyr::filter(settled_rows, .data$puf_year <= 2023),
            new_paths$cache)
  if (has_2024) {
    save_rows(dplyr::filter(settled_rows, .data$puf_year == 2024),
              name_2024_file(new_paths))
  }
  dplyr::filter(settled_rows, .data$puf_year <= 2023)
}

#' @noRd
count_physician_types <- function(input_paths, new_paths, known_counts,
                                  verbose = TRUE) {
  paper_study <- build_study_rows(input_paths, verbose)
  paper_counts <- stop_on_other_study(count_study(paper_study), known_counts,
                                      verbose)
  settled_rows <- make_new_sling_files(input_paths, new_paths, verbose)
  every_study <- build_study_rows(new_paths, verbose)
  # a physician in the paper that year must still be there
  lost_rows <- dplyr::anti_join(
    paper_study$cohort_volume, every_study$cohort_volume,
    by = c("Rndrng_NPI", "puf_year", "specialty_group", "annual_sling_count")
  )
  assertthat::assert_that(
    nrow(lost_rows) == 0,
    msg = "Stop. A row of the paper changed, and only new rows may be added."
  )
  placed_rows <- settled_rows |>
    dplyr::left_join(
      dplyr::select(every_study$cohort_volume, "Rndrng_NPI", "puf_year",
                    "specialty_group"),
      by = c("Rndrng_NPI", "puf_year"), relationship = "many-to-one"
    ) |>
    dplyr::mutate(surgeon_group = dplyr::if_else(
      .data$placed_by == added_kinds[4], "Left out, paid as an assistant",
      name_groups(.data$specialty_group)
    ))
  every_counts <- count_study(every_study)
  slings_added <- sum(settled_rows$Tot_Srvcs[
    settled_rows$placed_by %in% added_kinds[1:3]
  ])
  log_step("Slings added by the rules: ", slings_added, "; new cohort minus ",
           "the paper's: ", every_counts$slings - paper_counts$slings,
           verbose = verbose)
  yearly <- dplyr::full_join(
    count_by_year(paper_study$cohort_volume),
    count_by_year(every_study$cohort_volume),
    by = "puf_year", suffix = c("_paper", "_every_type")
  )
  list(
    added_by_listed_type = count_added_rows(placed_rows, "first_listed_type"),
    added_by_how_placed = count_added_rows(placed_rows, "placed_by"),
    added_by_group = count_added_rows(placed_rows, "surgeon_group"),
    added_by_year = count_added_rows(placed_rows, "puf_year") |>
      dplyr::arrange(.data$puf_year),
    added_by_year_and_group =
      count_added_rows(placed_rows, "puf_year", "surgeon_group") |>
        dplyr::arrange(.data$puf_year, .data$surgeon_group),
    paper_and_every_type = compare_studies(paper_counts, every_counts),
    yearly_share = yearly
  )
}

# ---- The appendix checks ----

#' @noRd
read_missed_active <- function(connection, count_year, obgyn_ids, urology_ids,
                               verbose = TRUE) {
  # board-listed urogynecologists whom Medicare lists that year under a type
  # that isn't OB/GYN or urology, with the same rules as the sling rows
  listed_types <- read_provider_types(
    connection, unique(c(obgyn_ids, urology_ids)), 2013:2023, verbose
  )
  missed_years <- listed_types |>
    dplyr::filter(.data$year == count_year,
                  !is_known_type(.data$listed_type),
                  !is_nonphysician(.data$listed_type)) |>
    dplyr::transmute(.data$Rndrng_NPI, puf_year = .data$year)
  nearest_types <- listed_types |>
    dplyr::filter(is_known_type(.data$listed_type)) |>
    dplyr::mutate(source_order = 1) |>
    find_nearest_type(missed_years = missed_years)
  missed_years |>
    dplyr::left_join(nearest_types, by = c("Rndrng_NPI", "puf_year"),
                     relationship = "one-to-one") |>
    dplyr::transmute(
      physician_id = .data$Rndrng_NPI, year = .data$puf_year,
      provider_type = dplyr::case_when(
        .data$Rndrng_NPI %in% urology_ids ~ "Urology",
        !is.na(.data$own_type) ~ .data$own_type,
        TRUE ~ "Obstetrics & Gynecology"
      )
    )
}

#' @noRd
compare_silent <- function(paper_rows, new_rows) {
  # are the generalists without Medicare activity still the same people?
  silent_in <- function(status_rows) {
    status_rows$Rndrng_NPI[status_rows$practice_status == status_levels[4]]
  }
  in_paper <- silent_in(paper_rows)
  in_new <- silent_in(new_rows)
  count_or_hide <- function(ids) {
    if (length(ids) %in% 1:10) "<11" else as.character(length(ids))
  }
  tibble::tibble(
    same_people = setequal(in_paper, in_new),
    n_paper = count_or_hide(in_paper), n_new = count_or_hide(in_new),
    paper_only = count_or_hide(setdiff(in_paper, in_new)),
    new_only = count_or_hide(setdiff(in_new, in_paper))
  )
}

#' @noRd
check_files_again <- function(input_paths, new_paths, verbose = TRUE) {
  # three facts that the supplement gives about Medicare's file by provider
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  new_volume <- build_generalist_cohort(new_paths, verbose)$cohort_volume
  main_volume <- build_study_rows(new_paths, FALSE)$cohort_volume
  active_rows <- read_active_physicians(
    connection, 2013:2023,
    read_urogynecologist_ids(new_paths, new_volume, verbose), verbose
  )
  find_status <- function(paths) {
    outcome_rows <- build_generalist_cohort(paths, verbose)$outcome_rows
    classify_practice(outcome_rows, read_medicare_activity(
      connection, outcome_rows$Rndrng_NPI, 2013:2023, FALSE
    ), 2022:2023, verbose)
  }
  file_tables <- list(
    active_coverage = check_active_coverage(new_volume, active_rows, 90,
                                            verbose),
    active_urogynecologists = count_active_urogynecologists(
      connection, new_paths, main_volume, 2023, verbose
    ),
    silent_generalists = compare_silent(find_status(input_paths),
                                        find_status(new_paths))
  )
  purrr::iwalk(file_tables, function(table_rows, table_name) {
    log_table(table_rows, table_name, verbose)
    write_aggregate(table_rows, paste0(table_name, ".csv"),
                    file.path(new_paths$tables_folder, "file_checks"), verbose)
  })
  file_tables
}

#' @noRd
rerun_appendix <- function(input_paths, new_paths, roster_paths, county_folder,
                           n_resamples = 1000, verbose = TRUE) {
  # the paper's guards stay on, but each one holds the check to the new numbers
  # that an earlier step of this rerun has given
  new_counts <- count_study(build_study_rows(new_paths, verbose))
  new_totals <- c(new_counts$physicians, new_counts$slings)
  new_rise <- round(new_counts$rise, 1)
  ascertainment_path <- "tables/table_s1_ascertainment_by_year.csv"
  read_equal_pct <- function() {
    readr::read_csv(file.path(new_paths$tables_folder, "free_checks",
                              "cut_off_rise.csv"), show_col_types = FALSE) |>
      dplyr::filter(.data$approach == cut_off_approaches[1]) |>
      dplyr::pull("pct_of_rise") |>
      round(1)
  }
  read_ratio <- function() {
    readr::read_csv(file.path(new_paths$tables_folder, "four_groups",
                              "risk_ratios.csv"), show_col_types = FALSE) |>
      dplyr::filter(.data$comparison == "Trained in OB/GYN",
                    .data$outcome == "Slings visible again",
                    .data$model == "Baseline volume") |>
      dplyr::select("risk_ratio", "conf_low", "conf_high") |>
      unlist(use.names = FALSE) |>
      round(1)
  }
  check_list <- list(
    cut_off_and_sources = function() run_free_checks(
      new_paths, roster_paths, "full", ascertainment_path,
      known_totals = new_totals, known_rise = new_rise,
      n_resamples = n_resamples, verbose = verbose
    ),
    unequal_loss = function() run_unequal_loss(
      new_paths, "full", ascertainment_path, new_totals, new_rise,
      read_equal_pct(), n_resamples, verbose = verbose
    ),
    county_plans = function() run_county_plans(
      new_paths, county_folder, "full", known_totals = new_totals,
      known_rise = new_rise, known_equal_pct = read_equal_pct(),
      n_resamples = n_resamples, verbose = verbose
    ),
    certification_timing = function() run_certification_timing(
      new_paths, roster_paths, step = "full", known_totals = new_totals,
      known_rise = new_rise, known_ratio = read_ratio(),
      n_resamples = n_resamples, verbose = verbose
    ),
    files = function() check_files_again(input_paths, new_paths, verbose)
  )
  # one check that stops doesn't hold up the others, but the step then fails
  finished <- purrr::imap(check_list, function(run_check, check_name) {
    log_step("Appendix check: ", check_name, verbose = verbose)
    tryCatch(run_check(), error = function(raised) {
      log_step(check_name, " STOPPED: ", stringr::str_replace_all(
        conditionMessage(raised), "\\b1\\d{9}\\b", "[number hidden]"
      ), verbose = TRUE)
      NULL
    })
  })
  stopped_checks <- names(finished)[purrr::map_lgl(finished, is.null)]
  assertthat::assert_that(
    length(stopped_checks) == 0,
    msg = paste("Stop. These appendix checks didn't finish:",
                paste(stopped_checks, collapse = ", "))
  )
  finished
}

#' Count and rerun the study with every physician type that did a sling
#'
#' The paper keeps sling rows that Medicare lists as obstetrics and gynecology
#' or urology. This adds the rows of every other physician, such as "Undefined
#' Physician type". A doctor's own record in another year decides the
#' specialty, then the OB/GYN board's list. The rest become "Other physicians".
#' The paper's files and tables are read and never written over.
#'
#' @param input_paths Named list of paths from `default_input_paths()`.
#' @param step One of the steps. "count" rebuilds the paper's numbers, makes
#'   the new sling file and compares the two. "trial" reruns 100 clinicians a
#'   year. "study" reruns the whole study, and 2024 if its rows are there.
#'   "followup" reruns the follow-up of generalists and urogynecologists.
#'   "appendix" reruns the supporting checks and needs "followup" first.
#' @param known_counts Named list with the paper's `physicians`, `slings`,
#'   `generalists` and `observed_again`. "count" stops if they don't come back.
#' @param cms_counts Tibble from `read_cms_counts()`: Medicare's own number of
#'   sling rows a year. Used by "trial" and "study".
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#' @param roster_paths Character vector of board rosters with certification
#'   dates. Used by "followup" and "appendix".
#' @param county_folder Folder with Medicare's county files. Used by
#'   "appendix".
#' @param n_resamples Number of bootstrap samples in the appendix checks.
#'
#' @return Named list of tibbles, each also written as a CSV in the
#'   `all_physician_types` folder inside `tables_folder`.
#'
#' @importFrom assertthat assert_that is.flag
#' @importFrom dplyr anti_join arrange bind_rows case_when coalesce distinct
#' @importFrom dplyr filter full_join if_else inner_join left_join mutate
#' @importFrom dplyr n_distinct pull select summarise transmute
#' @importFrom purrr imap iwalk map_dbl map_lgl pmap
#' @importFrom stringr str_detect regex
#' @importFrom tibble tibble
#'
#' @examples
#' \dontrun{
#' the_paper <- list(physicians = 1507, slings = 139296, generalists = 398,
#'                   observed_again = 78)
#' medicare_counts <- read_cms_counts("inputs/cms_sling_row_counts.csv")
#' # Example 1: what was left out (the new numbers shown are made up)
#' run_physician_types(
#'   input_paths = default_input_paths(), step = "count",
#'   known_counts = the_paper, cms_counts = medicare_counts, verbose = TRUE,
#'   roster_paths = character(), county_folder = "county_files",
#'   n_resamples = 1000
#' )$paper_and_every_type
#' #>   measure                     paper every_type change
#' #> 1 Physicians                   1507       1530     23
#' #> 2 Slings                     139296     141000   1704
#' # Example 2: the whole study, for one table
#' run_physician_types(
#'   input_paths = default_input_paths(), step = "study",
#'   known_counts = the_paper, cms_counts = medicare_counts, verbose = TRUE,
#'   roster_paths = character(), county_folder = "county_files",
#'   n_resamples = 1000
#' )$gee_estimates
#' #> One row for each model term, with its cohort in the first column
#' # Example 3: the follow-up, quietly, with a roster that holds dates
#' run_physician_types(
#'   input_paths = default_input_paths(), step = "followup",
#'   known_counts = the_paper, cms_counts = medicare_counts, verbose = FALSE,
#'   roster_paths = "abog_with_dates.csv", county_folder = "county_files",
#'   n_resamples = 1000
#' )$four_groups$practice_status
#' #> One row for each status, for generalists and urogynecologists
#' }
#' @export
run_physician_types <- function(input_paths,
                                step = c("count", "trial", "study", "followup",
                                         "appendix"),
                                known_counts = NULL, cms_counts = NULL,
                                verbose = TRUE, roster_paths = character(),
                                county_folder = "county_files",
                                n_resamples = 1000) {
  step <- match.arg(step)
  assertthat::assert_that(is.list(input_paths), assertthat::is.flag(verbose),
                          is.character(roster_paths))
  new_paths <- name_new_paths(input_paths)
  log_step("Inputs: step ", step, ", sling file ", input_paths$cache,
           ", database ", input_paths$medicare_database, ", tables in ",
           new_paths$tables_folder, verbose = verbose)
  if (step == "count") {
    count_tables <- count_physician_types(input_paths, new_paths, known_counts,
                                          verbose)
    purrr::iwalk(count_tables, function(table_rows, table_name) {
      log_table(table_rows, table_name, verbose)
      write_aggregate(table_rows, paste0(table_name, ".csv"),
                      file.path(new_paths$tables_folder, "count"), verbose)
    })
    log_step("Finished the count step", verbose = verbose)
    return(invisible(count_tables))
  }
  assertthat::assert_that(file.exists(new_paths$cache),
                          msg = "Stop. Run the count step first.")
  if (step == "followup") {
    return(invisible(rerun_followup(new_paths, roster_paths, verbose)))
  }
  if (step == "appendix") {
    return(invisible(rerun_appendix(input_paths, new_paths, roster_paths,
                                    county_folder, n_resamples, verbose)))
  }
  # the urology totals in cms_counts are for Medicare's own labels, which the
  # new file changes, so only the number of rows is checked
  row_counts <- dplyr::select(cms_counts, "year", "cms_sling_rows")
  study_step <- if (step == "trial") "trial" else "full"
  study_tables <- run_whole_study(new_paths, study_step, NULL,
                                  dplyr::filter(row_counts, .data$year <= 2023),
                                  verbose)
  if (file.exists(name_2024_file(new_paths))) {
    study_tables$with_2024 <- run_sling_update(new_paths, study_step, NULL,
                                               row_counts, verbose)
  }
  log_step("Finished the ", step, " step", verbose = verbose)
  invisible(study_tables)
}

#' @noRd
rerun_followup <- function(new_paths, roster_paths, verbose = TRUE) {
  followup_tables <- list(
    generalists = run_generalist_analysis(new_paths, "full", verbose),
    activity = run_activity_analysis(new_paths, "full", verbose)
  )
  # NULL and NA: these are new numbers, so there is nothing to hold them to
  followup_tables$four_groups <- run_tracing_analysis(
    new_paths, roster_paths, "full", known_status = NULL, known_ratio = NULL,
    tables_subfolder = "four_groups", verbose = verbose,
    known_group_counts = rep(NA_real_, 4)
  )
  log_step("Finished the followup step", verbose = verbose)
  followup_tables
}
