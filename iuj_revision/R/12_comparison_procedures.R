# Is the loss of generalists particular to slings? Uses every active general
# urologist and OB/GYN as the denominator, and other procedures by the same
# physicians as the comparison. Definitions: GENERALIST_PLAN.md, Part 3.

#' @noRd
comparison_codes <- c(
  list("Sling" = "57288"),
  work_codes[c("Prolapse repair", "Urethral bulking",
               "Bladder botulinum toxin")],
  # tibial stimulation (64566) is left out because staff often give it
  list("Sacral nerve stimulation" = c("64561", "64581", "64590")),
  work_codes[c("Cystoscopy", "Hysterectomy")]
)

#' @noRd
min_visible_years <- 100

#' @noRd
pick_named_column <- function(connection, table_name, wanted_name) {
  field_names <- DBI::dbListFields(connection, table_name)
  found_name <- field_names[tolower(field_names) == tolower(wanted_name)]
  assertthat::assert_that(
    length(found_name) == 1,
    msg = paste("No single", wanted_name, "column in", table_name)
  )
  found_name
}

#' @noRd
read_active_physicians <- function(connection, years, urogynecologist_ids,
                                   verbose = TRUE, keep_type = FALSE) {
  active_rows <- find_year_tables(connection, "part_b", years) |>
    purrr::pmap(function(table_name, year) {
      type_column <- pick_named_column(connection, table_name,
                                       "Rndrng_Prvdr_Type")
      DBI::dbGetQuery(connection, sprintf(
        paste("SELECT DISTINCT replace(CAST(\"%s\" AS VARCHAR), '.0', '')",
              "AS physician_id, \"%s\" AS provider_type,",
              "\"%s\" AS n_patients FROM \"%s\"",
              "WHERE \"%s\" = 'Urology' OR \"%s\" LIKE 'Obstetrics%%Gyn%%'"),
        pick_npi_column(connection, table_name), type_column,
        pick_named_column(connection, table_name, "Tot_Benes"), table_name,
        type_column, type_column
      )) |>
        tibble::as_tibble() |>
        dplyr::mutate(year = as.integer(year))
    }) |>
    dplyr::bind_rows() |>
    dplyr::mutate(
      n_patients = as.numeric(.data$n_patients),
      physician_group = dplyr::case_when(
        .data$physician_id %in% urogynecologist_ids ~ "Urogynecology",
        .data$provider_type == "Urology" ~ "General urology",
        TRUE ~ "General OB/GYN"
      )
    ) |>
    dplyr::select(-dplyr::any_of(if (!keep_type) "provider_type"))
  check_table(active_rows, c("physician_id", "year", "n_patients"),
              c("physician_id", "year"), "Active physicians")
  dplyr::count(active_rows, .data$year, .data$physician_group) |>
    tidyr::pivot_wider(names_from = "physician_group", values_from = "n") |>
    log_table("Active physicians", verbose)
  active_rows
}

#' @noRd
read_procedure_work <- function(connection, years, verbose = TRUE) {
  code_labels <- utils::stack(comparison_codes) |>
    dplyr::transmute(code = as.character(.data$values),
                     procedure = as.character(.data$ind))
  find_year_tables(connection, "service", years) |>
    purrr::pmap(function(table_name, year) {
      yearly_rows <- DBI::dbGetQuery(connection, sprintf(
        paste("SELECT physician_id, code, SUM(n_services) AS n_services FROM",
              "(SELECT DISTINCT replace(CAST(\"%s\" AS VARCHAR), '.0', '')",
              "AS physician_id, CAST(\"HCPCS_Cd\" AS VARCHAR) AS code,",
              "\"Place_Of_Srvc\", \"Tot_Benes\", \"Avg_Mdcr_Alowd_Amt\",",
              "CAST(\"Tot_Srvcs\" AS DOUBLE) AS n_services FROM \"%s\"",
              "WHERE CAST(\"HCPCS_Cd\" AS VARCHAR) IN (%s)) AS line_rows",
              "GROUP BY physician_id, code"),
        pick_npi_column(connection, table_name), table_name,
        paste0("'", code_labels$code, "'", collapse = ", ")
      )) |>
        tibble::as_tibble() |>
        dplyr::mutate(dplyr::across(c("physician_id", "code"), as.character),
                      n_services = as.numeric(.data$n_services)) |>
        dplyr::inner_join(code_labels, by = "code",
                          relationship = "many-to-one") |>
        dplyr::summarise(n_services = sum(.data$n_services),
                         .by = c("physician_id", "procedure")) |>
        dplyr::mutate(year = as.integer(year))
      log_step(table_name, ": ", nrow(yearly_rows), " physician-procedures",
               verbose = verbose)
      yearly_rows
    }) |>
    dplyr::bind_rows()
}

#' @noRd
check_active_coverage <- function(cohort_rows, active_rows, min_pct_found = 95,
                                  verbose = TRUE) {
  # sling surgeons billed that year, so the active list must hold them
  coverage <- cohort_rows |>
    dplyr::distinct(.data$Rndrng_NPI, .data$puf_year) |>
    dplyr::left_join(
      dplyr::transmute(active_rows, Rndrng_NPI = .data$physician_id,
                       puf_year = .data$year, is_found = TRUE),
      by = c("Rndrng_NPI", "puf_year"), relationship = "one-to-one"
    ) |>
    dplyr::summarise(n_surgeons = dplyr::n(),
                     pct_found = 100 * mean(!is.na(.data$is_found)),
                     .by = "puf_year")
  log_table(coverage, "Sling surgeons found among active physicians", verbose)
  assertthat::assert_that(
    all(coverage$pct_found >= min_pct_found),
    msg = paste0("Stop. Only ", round(min(coverage$pct_found)),
                 "% of sling surgeons are in the active list in one year.")
  )
  coverage
}

#' @noRd
build_procedure_years <- function(active_rows, work_rows) {
  procedure_years <- active_rows |>
    tidyr::expand_grid(procedure = names(comparison_codes)) |>
    dplyr::left_join(work_rows, by = c("physician_id", "year", "procedure"),
                     relationship = "one-to-one") |>
    dplyr::mutate(is_visible = as.integer(!is.na(.data$n_services)),
                  n_services = dplyr::coalesce(.data$n_services, 0))
  assertthat::assert_that(
    nrow(procedure_years) == nrow(active_rows) * length(comparison_codes)
  )
  procedure_years
}

#' @noRd
summarise_participation_rate <- function(procedure_years) {
  dplyr::summarise(procedure_years, n_active = dplyr::n(),
                   n_visible = sum(.data$is_visible),
                   .by = c("physician_group", "procedure", "year"))
}

#' @noRd
hide_small_participation <- function(participation_rows, smallest_shown = 11) {
  participation_rows |>
    dplyr::mutate(
      is_small = .data$n_visible > 0 & .data$n_visible < smallest_shown,
      pct_visible = dplyr::if_else(.data$is_small, "hidden", sprintf(
        "%.2f", 100 * .data$n_visible / .data$n_active
      )),
      n_visible = dplyr::if_else(.data$is_small, paste0("<", smallest_shown),
                                 as.character(.data$n_visible))
    ) |>
    dplyr::select(-"is_small")
}

#' @noRd
has_enough_cases <- function(model_rows) {
  # enough visible physician-years, seen in at least 8 of the 11 years
  visible_rows <- dplyr::filter(model_rows, .data$is_visible == 1)
  nrow(visible_rows) >= min_visible_years &&
    dplyr::n_distinct(visible_rows$year) >= 8
}

#' @noRd
fit_clustered_ratio <- function(model_formula, model_rows, term, conf_level) {
  # modified Poisson; physicians repeat, so errors are clustered by physician
  fitted_model <- stats::glm(model_formula, family = stats::poisson(),
                             data = model_rows)
  standard_error <- sqrt(diag(sandwich::vcovCL(
    fitted_model, cluster = model_rows$physician_id
  )))[[term]]
  estimate <- stats::coef(fitted_model)[[term]]
  critical_z <- stats::qnorm(1 - (1 - conf_level) / 2)
  tibble::tibble(
    ratio = exp(estimate),
    conf_low = exp(estimate - critical_z * standard_error),
    conf_high = exp(estimate + critical_z * standard_error),
    p_value = 2 * stats::pnorm(-abs(estimate / standard_error))
  )
}

#' @noRd
add_model_terms <- function(procedure_years) {
  dplyr::mutate(procedure_years, year_centered = .data$year - 2018,
                is_2020 = as.integer(.data$year == 2020),
                patient_doublings = log2(pmax(.data$n_patients, 1)))
}

#' @noRd
fit_yearly_change <- function(procedure_years, conf_level = 0.95,
                              verbose = TRUE) {
  model_formulas <- list(
    "Year only" = is_visible ~ year_centered + is_2020,
    # a shrinking Medicare panel alone could push a surgeon below 11
    "Adjusted for all Medicare patients" =
      is_visible ~ year_centered + is_2020 + patient_doublings
  )
  yearly_change <- add_model_terms(procedure_years) |>
    dplyr::group_by(.data$physician_group, .data$procedure) |>
    dplyr::group_modify(function(model_rows, group_key) {
      can_be_read <- has_enough_cases(model_rows)
      purrr::imap(model_formulas, function(model_formula, model_name) {
        fitted_row <- if (can_be_read) {
          fit_clustered_ratio(model_formula, model_rows, "year_centered",
                              conf_level)
        } else {
          tibble::tibble(ratio = NA_real_, conf_low = NA_real_,
                         conf_high = NA_real_, p_value = NA_real_)
        }
        dplyr::mutate(fitted_row, model = model_name, can_be_read = can_be_read)
      }) |>
        dplyr::bind_rows()
    }) |>
    dplyr::ungroup() |>
    dplyr::rename(risk_ratio = "ratio") |>
    dplyr::relocate("model", .after = "procedure")
  log_table(yearly_change, "Yearly change in the share of active physicians",
            verbose)
}

#' @noRd
fit_sling_contrasts <- function(procedure_years, conf_level = 0.95,
                                verbose = TRUE) {
  contrast_group <- function(group_rows, group_key) {
    enough_cases <- purrr::keep(unique(group_rows$procedure), function(label) {
      has_enough_cases(dplyr::filter(group_rows, .data$procedure == label))
    })
    if (!"Sling" %in% enough_cases) {
      return(tibble::tibble())
    }
    purrr::map(setdiff(enough_cases, "Sling"), function(other_procedure) {
      model_rows <- group_rows |>
        dplyr::filter(.data$procedure %in% c("Sling", other_procedure)) |>
        dplyr::mutate(is_sling = as.integer(.data$procedure == "Sling"))
      # below 1: slings fell faster than the other procedure did
      fit_clustered_ratio(is_visible ~ is_sling * year_centered +
                            is_sling * is_2020,
                          model_rows, "is_sling:year_centered", conf_level) |>
        dplyr::mutate(compared_with = other_procedure)
    }) |>
      dplyr::bind_rows()
  }
  contrasts <- add_model_terms(procedure_years) |>
    dplyr::group_by(.data$physician_group) |>
    dplyr::group_modify(contrast_group) |>
    dplyr::ungroup()
  assertthat::assert_that(
    nrow(contrasts) > 0, msg = "Too few visible slings to compare procedures."
  )
  contrasts <- dplyr::select(contrasts, "physician_group", "compared_with",
                             ratio_of_ratios = "ratio", "conf_low",
                             "conf_high", "p_value")
  log_table(contrasts, "Slings against other procedures, per year", verbose)
}

#' @noRd
summarise_urogynecology_share <- function(procedure_years) {
  procedure_years |>
    dplyr::summarise(
      # the share comes first, because summarise() then replaces n_services
      pct_urogynecology = 100 * sum(.data$n_services[
        .data$physician_group == "Urogynecology"
      ]) / sum(.data$n_services),
      n_services = sum(.data$n_services), .by = c("procedure", "year")
    ) |>
    dplyr::filter(.data$n_services > 0) |>
    dplyr::mutate(points_per_year = stats::cov(
      .data$year, .data$pct_urogynecology
    ) / stats::var(.data$year), .by = "procedure")
}

#' @noRd
read_urogynecologist_ids <- function(input_paths, cohort_volume,
                                     verbose = TRUE) {
  # rosters add certified physicians who never had a visible sling
  abog_rows <- readr::read_csv(input_paths$abog, col_types = readr::cols(
    .default = readr::col_character()
  )) |>
    dplyr::filter(stringr::str_detect(.data$subspecialty, stringr::regex(
      "Female Pelvic Medicine|Urogynecology|^URPS$|^FPM", ignore_case = TRUE
    )))
  abu_rows <- readr::read_csv(input_paths$abu, col_types = readr::cols(
    .default = readr::col_character()
  ))
  cohort_ids <- cohort_volume$Rndrng_NPI[
    cohort_volume$specialty_group %in% urps_specialties
  ]
  log_step("Urogynecologists: ", nrow(abog_rows), " in the OB/GYN roster, ",
           nrow(abu_rows), " in the urology roster, ",
           dplyr::n_distinct(cohort_ids), " in the cohort", verbose = verbose)
  assertthat::assert_that(nrow(abog_rows) > 0,
                          msg = "No urogynecologists in the OB/GYN roster")
  unique(stats::na.omit(c(abog_rows$npi, abu_rows$npi, cohort_ids)))
}

#' Compare the loss of sling surgeons with other procedures
#'
#' For each year, counts the share of active general urologists, general
#' OB/GYNs and urogynecologists with at least 11 Medicare patients for a sling
#' and for six other procedures. Then tests whether slings fell faster than the
#' other procedures among the same physicians.
#'
#' @param input_paths Named list as in [run_activity_analysis()].
#' @param step "check" (is every sling surgeon in the active list?), "trial"
#'   (5,000 physicians) or "full".
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Named list of tibbles, each also written as a CSV in `comparison`
#'   inside `tables_folder`: `coverage`, `participation`, `yearly_change`,
#'   `sling_contrasts` and `urogynecology_share`.
#'
#' @importFrom DBI dbGetQuery dbDisconnect dbListFields
#' @importFrom dplyr filter mutate summarise group_modify
#' @importFrom purrr map imap iwalk keep pmap
#' @importFrom sandwich vcovCL
#' @importFrom tidyr expand_grid pivot_wider
#' @importFrom assertthat assert_that
#'
#' @examples
#' \dontrun{
#' study_inputs <- default_input_paths()
#' # 1. Is the denominator complete? One row a year, pct_found 95 or more
#' run_comparison_analysis(
#'   input_paths = study_inputs, step = "check", verbose = TRUE
#' )$coverage
#' # 2. Smoke test on 5,000 physicians
#' run_comparison_analysis(
#'   input_paths = study_inputs, step = "trial", verbose = TRUE
#' )$participation
#' # 3. Everything, quietly. ratio_of_ratios below 1: slings fell faster
#' run_comparison_analysis(
#'   input_paths = study_inputs, step = "full", verbose = FALSE
#' )$sling_contrasts
#' }
#' @export
run_comparison_analysis <- function(input_paths,
                                    step = c("check", "trial", "full"),
                                    verbose = TRUE) {
  step <- match.arg(step)
  check_verbose(verbose)
  check_update_inputs(input_paths, verbose)

  # Phase 1: the published cohort, and everyone who was active
  cohort_volume <- build_generalist_cohort(input_paths, verbose)$cohort_volume
  urogynecologist_ids <- read_urogynecologist_ids(input_paths, cohort_volume,
                                                  verbose)
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  find_year_tables(connection, "service", 2013:2023)
  active_rows <- read_active_physicians(connection, 2013:2023,
                                        urogynecologist_ids, verbose)
  comparison_tables <- list(
    coverage = check_active_coverage(cohort_volume, active_rows, 95, verbose)
  )
  if (step == "check") {
    return(invisible(comparison_tables))
  }
  if (step == "trial") {
    # sling surgeons first, so that the small run has something to model
    kept_ids <- utils::head(unique(c(cohort_volume$Rndrng_NPI,
                                     active_rows$physician_id)), 5000)
    active_rows <- dplyr::filter(active_rows, .data$physician_id %in% kept_ids)
  }

  # Phase 2: what each active physician did
  procedure_years <- build_procedure_years(
    active_rows, read_procedure_work(connection, 2013:2023, verbose)
  )
  log_step("Physician-year-procedure rows: ", nrow(procedure_years),
           verbose = verbose)

  # Phase 3: shares, yearly change and the comparison
  comparison_tables$participation <- hide_small_participation(
    summarise_participation_rate(procedure_years)
  )
  comparison_tables$yearly_change <- fit_yearly_change(procedure_years, 0.95,
                                                       verbose)
  comparison_tables$sling_contrasts <- fit_sling_contrasts(procedure_years,
                                                           0.95, verbose)
  comparison_tables$urogynecology_share <- summarise_urogynecology_share(
    procedure_years
  )

  # Phase 4: write
  tables_folder <- file.path(input_paths$tables_folder, "comparison",
                             if (step == "trial") "trial" else "")
  purrr::iwalk(comparison_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the comparison ", step, " step", verbose = verbose)
  comparison_tables
}
