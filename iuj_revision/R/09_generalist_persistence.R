# Which generalists stay visible as sling surgeons? Definitions follow
# GENERALIST_PLAN.md, written before any result was seen.

#' @noRd
generalist_groups <- c("Urology", "General OB/GYN")

#' @noRd
define_persistence <- function(cohort_volume, baseline_years = 2013:2014,
                               later_years = 2022:2023, verbose = TRUE,
                               groups = generalist_groups) {
  check_table(cohort_volume, c("Rndrng_NPI", "puf_year", "specialty_group",
                               "annual_sling_count"),
              c("Rndrng_NPI", "puf_year"), "cohort_volume")
  assertthat::assert_that(
    min(later_years) > max(baseline_years),
    msg = "The later years must come after the baseline years."
  )
  seen_later <- cohort_volume |>
    dplyr::filter(.data$puf_year %in% later_years) |>
    dplyr::pull("Rndrng_NPI") |>
    unique()
  outcome_rows <- cohort_volume |>
    dplyr::filter(.data$puf_year %in% baseline_years,
                  .data$specialty_group %in% groups) |>
    dplyr::arrange(.data$Rndrng_NPI, dplyr::desc(.data$puf_year)) |>
    dplyr::summarise(
      specialty_group = dplyr::first(.data$specialty_group),
      baseline_volume = mean(.data$annual_sling_count),
      .by = "Rndrng_NPI"
    ) |>
    dplyr::mutate(kept_visible = .data$Rndrng_NPI %in% seen_later)
  log_step("Baseline, ", paste(groups, collapse = " and "), ": ",
           nrow(outcome_rows), ", still visible: ",
           sum(outcome_rows$kept_visible), verbose = verbose)
  outcome_rows
}

#' @noRd
classify_rural <- function(ruca_code) {
  # primary RUCA 1 to 3 is metropolitan, 4 to 10 is not, 99 is not coded
  # quiet, because the warning would print a physician number in the log
  primary_code <- suppressWarnings(floor(as.numeric(ruca_code)))
  dplyr::case_when(primary_code %in% 1:3 ~ FALSE,
                   primary_code %in% 4:10 ~ TRUE, TRUE ~ NA)
}

#' @noRd
pick_column <- function(column_names, wanted) {
  simple_names <- stringr::str_remove_all(tolower(column_names), "[^a-z]")
  column_names[match(TRUE, simple_names %in% wanted)]
}

#' @noRd
read_doctor_archives <- function(archive_folder, physician_ids,
                                 verbose = TRUE) {
  # Medicare's archived doctor files; headers changed over the years
  assertthat::assert_that(dir.exists(archive_folder))
  archive_files <- list.files(archive_folder, "\\.csv$", recursive = TRUE,
                              full.names = TRUE, ignore.case = TRUE)
  read_one <- function(file_path) {
    header <- names(readr::read_csv(
      file_path, n_max = 0, show_col_types = FALSE, name_repair = "minimal",
      col_types = readr::cols(.default = readr::col_character())
    ))
    id_column <- pick_column(header, "npi")
    year_column <- pick_column(header, c("graduationyear", "grdyr"))
    sex_column <- pick_column(header, c("gender", "gndr"))
    if (is.na(id_column) || is.na(year_column) || is.na(sex_column)) {
      return(NULL)
    }
    keep_physicians <- function(piece, position) {
      dplyr::filter(piece, .data[[id_column]] %in% physician_ids)
    }
    matched_rows <- readr::read_csv_chunked(
      file_path, readr::DataFrameCallback$new(keep_physicians),
      chunk_size = 200000, progress = FALSE,
      col_types = do.call(readr::cols_only, stats::setNames(
        rep(list(readr::col_character()), 3),
        c(id_column, year_column, sex_column)
      ))
    )
    log_step(basename(file_path), ": ", nrow(matched_rows), " matched rows",
             verbose = verbose)
    dplyr::select(matched_rows,
                  Rndrng_NPI = dplyr::all_of(id_column),
                  graduation_year = dplyr::all_of(year_column),
                  doctor_file_sex = dplyr::all_of(sex_column))
  }
  matched_rows <- purrr::map(archive_files, read_one) |>
    dplyr::bind_rows()
  assertthat::assert_that(
    nrow(matched_rows) > 0,
    msg = paste("No doctor file with graduation year matched in",
                archive_folder)
  )
  matched_rows |>
    dplyr::mutate(
      graduation_year = suppressWarnings(as.integer(.data$graduation_year)),
      doctor_file_sex = toupper(substr(.data$doctor_file_sex, 1, 1))
    ) |>
    dplyr::summarise(
      # years more than one apart are treated as unknown, not averaged
      graduation_year = if (all(is.na(.data$graduation_year)) ||
                              diff(range(.data$graduation_year,
                                         na.rm = TRUE)) > 1) {
        NA_integer_
      } else {
        min(.data$graduation_year, na.rm = TRUE)
      },
      doctor_file_sex = if (dplyr::n_distinct(
        .data$doctor_file_sex[.data$doctor_file_sex %in% c("F", "M")]
      ) == 1) {
        dplyr::first(
          .data$doctor_file_sex[.data$doctor_file_sex %in% c("F", "M")]
        )
      } else {
        NA_character_
      },
      .by = "Rndrng_NPI"
    ) |>
    dplyr::arrange(.data$Rndrng_NPI)
}

#' @noRd
add_characteristics <- function(outcome_rows, cached_rows, doctor_rows,
                                reference_year = 2013, verbose = TRUE) {
  # rural practice as billed at baseline; sex from the claims file if it is
  # there, otherwise from the doctor files
  practice_rows <- cached_rows |>
    dplyr::filter(.data$Rndrng_NPI %in% outcome_rows$Rndrng_NPI) |>
    dplyr::arrange(.data$puf_year) |>
    dplyr::summarise(
      is_rural = dplyr::first(stats::na.omit(
        classify_rural(.data$Rndrng_Prvdr_RUCA)
      )),
      claims_sex = if ("Rndrng_Prvdr_Gndr" %in% names(cached_rows)) {
        dplyr::first(stats::na.omit(.data$Rndrng_Prvdr_Gndr))
      } else {
        NA_character_
      },
      .by = "Rndrng_NPI"
    )
  described_rows <- outcome_rows |>
    dplyr::left_join(practice_rows, by = "Rndrng_NPI",
                     relationship = "one-to-one") |>
    dplyr::left_join(doctor_rows, by = "Rndrng_NPI",
                     relationship = "one-to-one") |>
    dplyr::mutate(
      sex = dplyr::case_match(
        dplyr::coalesce(.data$claims_sex, .data$doctor_file_sex),
        "F" ~ "Female", "M" ~ "Male"
      ),
      years_since_graduation = reference_year - .data$graduation_year,
      years_since_graduation = ifelse(
        dplyr::between(.data$years_since_graduation, 0, 65),
        .data$years_since_graduation, NA
      )
    ) |>
    dplyr::select("Rndrng_NPI", "specialty_group", "baseline_volume",
                  "kept_visible", "is_rural", "sex", "graduation_year",
                  "years_since_graduation")
  assertthat::assert_that(nrow(described_rows) == nrow(outcome_rows))
  log_step("Characteristics added for ", nrow(described_rows), " physicians",
           verbose = verbose)
  described_rows
}

#' @noRd
summarise_capture <- function(described_rows, max_gap_points = 10,
                              verbose = TRUE) {
  capture_rows <- described_rows |>
    dplyr::mutate(
      `Years since graduation` = !is.na(.data$years_since_graduation),
      Sex = !is.na(.data$sex), `Rural practice` = !is.na(.data$is_rural)
    ) |>
    tidyr::pivot_longer(
      c("Years since graduation", "Sex", "Rural practice"),
      names_to = "characteristic", values_to = "is_known"
    ) |>
    dplyr::summarise(
      pct_known_kept = 100 * mean(.data$is_known[.data$kept_visible]),
      pct_known_not_visible = 100 * mean(.data$is_known[!.data$kept_visible]),
      .by = "characteristic"
    ) |>
    dplyr::mutate(too_uneven = abs(
      .data$pct_known_kept - .data$pct_known_not_visible
    ) > max_gap_points)
  log_table(capture_rows, "How often each characteristic is known", verbose)
}

#' @noRd
mark_readable <- function(risk_ratios, capture_rows) {
  # a characteristic known far more often in one group is not to be read, and
  # neither is the joint model that contains it
  uneven <- capture_rows$characteristic[capture_rows$too_uneven]
  is_uneven <- purrr::map_lgl(
    risk_ratios$characteristic,
    function(name) any(startsWith(name, stringr::str_replace(
      uneven, "^Sex$", "Female"
    )))
  )
  dplyr::mutate(risk_ratios, can_be_read = !is_uneven &
                  !(.data$model == "Adjusted" & length(uneven) > 0))
}

#' @noRd
count_by_characteristic <- function(described_rows) {
  labelled_rows <- described_rows |>
    dplyr::mutate(
      Specialty = ifelse(.data$specialty_group == "Urology",
                         "General urologist", "General OB/GYN"),
      Sex = dplyr::coalesce(.data$sex, "Unknown"),
      `Practice location` = dplyr::case_when(
        is.na(.data$is_rural) ~ "Unknown",
        .data$is_rural ~ "Rural or small town",
        TRUE ~ "Metropolitan"
      ),
      `Years since graduation in 2013` = dplyr::case_when(
        is.na(.data$years_since_graduation) ~ "Unknown",
        .data$years_since_graduation < 15 ~ "Under 15",
        .data$years_since_graduation < 25 ~ "15 to 24", TRUE ~ "25 or more"
      ),
      `Medicare slings a year at baseline` = ifelse(
        .data$baseline_volume < 15, "11 to 14", "15 or more"
      )
    )
  labelled_rows |>
    tidyr::pivot_longer(
      c("Specialty", "Sex", "Practice location",
        "Years since graduation in 2013", "Medicare slings a year at baseline"),
      names_to = "characteristic", values_to = "level"
    ) |>
    dplyr::summarise(n_kept = sum(.data$kept_visible),
                     n_not_visible = sum(!.data$kept_visible),
                     .by = c("characteristic", "level")) |>
    dplyr::arrange(.data$characteristic, .data$level)
}

#' @noRd
hide_small_cells <- function(counts, smallest_shown = 11) {
  mask_column <- function(values) {
    is_small <- values < smallest_shown & values > 0
    shown_values <- as.character(values)
    shown_values[is_small] <- paste0("<", smallest_shown)
    if (sum(is_small) == 1 && length(values) > 1) {
      # one hidden cell could be worked out from the total
      next_smallest <- which(!is_small)[which.min(values[!is_small])]
      shown_values[next_smallest] <- "hidden"
    }
    shown_values
  }
  counts |>
    dplyr::mutate(
      pct_kept = sprintf("%.1f", 100 * .data$n_kept /
                           (.data$n_kept + .data$n_not_visible)),
      dplyr::across(c("n_kept", "n_not_visible"), mask_column),
      .by = "characteristic"
    ) |>
    dplyr::mutate(pct_kept = ifelse(
      stringr::str_detect(paste(.data$n_kept, .data$n_not_visible),
                          "<|hidden"), "hidden", .data$pct_kept
    ))
}

#' @noRd
tidy_risk_ratios <- function(fitted_model, model_name, conf_level) {
  robust_test <- lmtest::coeftest(
    fitted_model, vcov. = sandwich::vcovHC(fitted_model, type = "HC1")
  )
  critical_z <- stats::qnorm(1 - (1 - conf_level) / 2)
  term_labels <- c(
    graduation_decades = "Years since graduation, per 10",
    is_female = "Female", is_rural = "Rural practice",
    is_urologist = "Urologist (vs OB/GYN)",
    volume_doublings = "Baseline volume, per doubling"
  )
  tibble::tibble(
    model = model_name, term = rownames(robust_test),
    risk_ratio = exp(robust_test[, 1]),
    conf_low = exp(robust_test[, 1] - critical_z * robust_test[, 2]),
    conf_high = exp(robust_test[, 1] + critical_z * robust_test[, 2]),
    p_value = 2 * stats::pnorm(-abs(robust_test[, 1] / robust_test[, 2])),
    n_physicians = stats::nobs(fitted_model)
  ) |>
    dplyr::mutate(dplyr::across(dplyr::everything(), unname)) |>
    dplyr::filter(.data$term %in% names(term_labels)) |>
    dplyr::mutate(characteristic = unname(term_labels[.data$term]),
                  .after = "model") |>
    dplyr::select(-"term")
}

#' @noRd
prepare_model_rows <- function(described_rows) {
  described_rows |>
    dplyr::mutate(
      kept = as.integer(.data$kept_visible),
      graduation_decades = .data$years_since_graduation / 10,
      is_female = as.integer(.data$sex == "Female"),
      is_rural = as.integer(.data$is_rural),
      is_urologist = as.integer(.data$specialty_group == "Urology"),
      volume_doublings = log2(.data$baseline_volume)
    )
}

#' Compare generalists who stayed visible with those who did not
#'
#' Risk ratios from Poisson regression with robust standard errors. Each
#' characteristic is fitted alone, then beside baseline volume and specialty.
#' All characteristics enter one model only when at least 10 physicians with
#' the rarer outcome are available for each of its five terms.
#'
#' @param described_rows Tibble, one row per physician, with `kept_visible`,
#'   `specialty_group`, `baseline_volume`, `years_since_graduation`, `sex`
#'   ("Female" or "Male") and `is_rural`.
#' @param conf_level Confidence level between 0 and 1.
#' @param verbose Logical. Log inputs, steps and the returned table?
#'
#' @return Tibble of risk ratios with intervals, one row per model and term.
#'
#' @importFrom stats glm poisson as.formula
#' @importFrom dplyr mutate bind_rows filter
#' @importFrom purrr map
#' @importFrom lmtest coeftest
#' @importFrom sandwich vcovHC
#' @importFrom assertthat assert_that
#'
#' @examples
#' set.seed(1)
#' surgeons <- tibble::tibble(
#'   Rndrng_NPI = as.character(1:600),
#'   specialty_group = rep(c("Urology", "General OB/GYN"), 300),
#'   baseline_volume = 11 + stats::rpois(600, 8),
#'   years_since_graduation = stats::runif(600, 5, 40),
#'   sex = rep(c("Female", "Male", "Male"), 200),
#'   is_rural = rep(c(TRUE, FALSE, FALSE, FALSE), 150),
#'   kept_visible = stats::runif(600) < 0.3
#' )
#'
#' # 1. All three kinds of model are fitted
#' unique(fit_persistence_models(
#'   described_rows = surgeons, conf_level = 0.95, verbose = FALSE
#' )$model)
#' #> [1] "One at a time" "Volume and specialty only" "Adjusted"
#'
#' # 2. Too few physicians for the full model
#' "Adjusted" %in% fit_persistence_models(
#'   described_rows = surgeons[1:100, ], conf_level = 0.95, verbose = FALSE
#' )$model
#' #> [1] FALSE
#'
#' # 3. 90% intervals, with the log on
#' all(fit_persistence_models(
#'   described_rows = surgeons, conf_level = 0.90, verbose = TRUE
#' )$conf_low > 0)
#' #> [1] TRUE
#' @export
fit_persistence_models <- function(described_rows, conf_level = 0.95,
                                   verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(conf_level > 0, conf_level < 1)
  check_table(described_rows,
              c("Rndrng_NPI", "kept_visible", "baseline_volume"),
              "Rndrng_NPI", "described_rows")
  model_rows <- prepare_model_rows(described_rows)
  fit_formula <- function(right_side, model_name) {
    stats::glm(stats::as.formula(paste("kept ~", right_side)),
               family = stats::poisson(), data = model_rows) |>
      tidy_risk_ratios(model_name, conf_level)
  }
  tested_terms <- c("graduation_decades", "is_female", "is_rural")
  alone <- purrr::map(c(tested_terms, "is_urologist", "volume_doublings"),
                      fit_formula, model_name = "One at a time")
  beside_volume <- purrr::map(tested_terms, function(term) {
    fit_formula(paste(term, "+ is_urologist + volume_doublings"),
                "Volume and specialty only") |>
      utils::head(1)
  })
  complete_rows <- tidyr::drop_na(dplyr::select(
    model_rows, "kept", dplyr::all_of(tested_terms), "is_urologist",
    "volume_doublings"
  ))
  n_rarer <- min(sum(complete_rows$kept), sum(1 - complete_rows$kept))
  together <- if (n_rarer >= 50) {
    list(fit_formula(paste(c(tested_terms, "is_urologist",
                             "volume_doublings"), collapse = " + "),
                     "Adjusted"))
  } else {
    log_step("Only ", n_rarer, " physicians with the rarer outcome, so the ",
             "five-term model is not fitted", verbose = verbose)
    list()
  }
  risk_ratios <- dplyr::bind_rows(c(alone, beside_volume, together))
  log_table(risk_ratios, "Risk ratios for staying visible", verbose)
}

#' @noRd
expected_precision <- function(n_physicians, kept_shares, exposed_shares,
                               power = 0.8, verbose = TRUE) {
  # smallest risk ratio above 1 that a two-group comparison could detect
  detectable_ratio <- function(kept_share, exposed_share) {
    n_exposed <- n_physicians * exposed_share
    n_other <- n_physicians - n_exposed
    shortfall <- function(risk_ratio) {
      high_risk <- kept_share * risk_ratio
      standard_error <- sqrt(high_risk * (1 - high_risk) / n_exposed +
                               kept_share * (1 - kept_share) / n_other)
      (high_risk - kept_share) / standard_error -
        stats::qnorm(0.975) - stats::qnorm(power)
    }
    stats::uniroot(shortfall, c(1.001, 0.999 / kept_share))$root
  }
  precision <- tidyr::expand_grid(kept_share = kept_shares,
                                  exposed_share = exposed_shares) |>
    dplyr::mutate(
      n_physicians = n_physicians, .before = 1
    ) |>
    dplyr::mutate(smallest_detectable_risk_ratio = purrr::map2_dbl(
      .data$kept_share, .data$exposed_share, detectable_ratio
    ))
  log_table(precision, "Expected precision", verbose)
}

#' @noRd
build_two_year_rows <- function(cohort_volume, last_year = 2023,
                                verbose = TRUE) {
  generalist_years <- cohort_volume |>
    dplyr::filter(.data$specialty_group %in% generalist_groups,
                  .data$puf_year <= last_year) |>
    dplyr::arrange(.data$Rndrng_NPI, .data$puf_year)
  seen_keys <- cohort_volume |>
    dplyr::filter(.data$puf_year <= last_year) |>
    dplyr::transmute(key = paste(.data$Rndrng_NPI, .data$puf_year)) |>
    dplyr::pull("key")
  follow_rows <- generalist_years |>
    dplyr::filter(.data$puf_year <= last_year - 2) |>
    dplyr::mutate(seen_within_two_years = as.integer(
      paste(.data$Rndrng_NPI, .data$puf_year + 1) %in% seen_keys |
        paste(.data$Rndrng_NPI, .data$puf_year + 2) %in% seen_keys
    ))
  log_step("Two-year rows: ", nrow(follow_rows), verbose = verbose)
  follow_rows
}

#' @noRd
fit_two_year_model <- function(follow_rows, described_people, conf_level = 0.95,
                               verbose = TRUE) {
  # generalized estimating equation, because physicians repeat
  model_rows <- follow_rows |>
    dplyr::inner_join(
      dplyr::select(described_people, "Rndrng_NPI", "is_rural", "sex",
                    "graduation_year"),
      by = "Rndrng_NPI", relationship = "many-to-one"
    ) |>
    dplyr::mutate(
      graduation_decades = (.data$puf_year - .data$graduation_year) / 10,
      is_female = as.integer(.data$sex == "Female"),
      is_rural = as.integer(.data$is_rural),
      is_urologist = as.integer(.data$specialty_group == "Urology"),
      volume_doublings = log2(.data$annual_sling_count),
      year_factor = factor(.data$puf_year),
      cluster_id = as.integer(factor(.data$Rndrng_NPI))
    ) |>
    dplyr::select("seen_within_two_years", "graduation_decades", "is_female",
                  "is_rural", "is_urologist", "volume_doublings",
                  "year_factor", "cluster_id") |>
    tidyr::drop_na() |>
    dplyr::arrange(.data$cluster_id) |>
    as.data.frame()
  fitted_model <- geepack::geeglm(
    seen_within_two_years ~ graduation_decades + is_female + is_rural +
      is_urologist + volume_doublings + year_factor,
    id = cluster_id, data = model_rows, family = stats::poisson(),
    corstr = "independence"
  )
  estimates <- stats::coef(summary(fitted_model))
  critical_z <- stats::qnorm(1 - (1 - conf_level) / 2)
  two_year_ratios <- tibble::tibble(
    characteristic = c("Years since graduation, per 10", "Female",
                       "Rural practice", "Urologist (vs OB/GYN)",
                       "Volume that year, per doubling"),
    risk_ratio = exp(estimates[2:6, 1]),
    conf_low = exp(estimates[2:6, 1] - critical_z * estimates[2:6, 2]),
    conf_high = exp(estimates[2:6, 1] + critical_z * estimates[2:6, 2]),
    p_value = estimates[2:6, 4], n_physician_years = nrow(model_rows),
    n_physicians = dplyr::n_distinct(model_rows$cluster_id)
  )
  log_table(two_year_ratios, "Seen again within two years", verbose)
}

#' @noRd
describe_current_surgeons <- function(cohort_volume, cached_rows, doctor_rows,
                                      current_years = 2022:2023,
                                      verbose = TRUE) {
  # who performs visible slings now: generalists beside urogynecologists
  current_rows <- cohort_volume |>
    dplyr::filter(.data$puf_year %in% current_years,
                  .data$specialty_group != "MIGS") |>
    dplyr::arrange(.data$Rndrng_NPI, dplyr::desc(.data$puf_year)) |>
    dplyr::summarise(
      specialty_group = dplyr::first(.data$specialty_group),
      baseline_volume = mean(.data$annual_sling_count), .by = "Rndrng_NPI"
    ) |>
    dplyr::mutate(kept_visible = .data$specialty_group %in% generalist_groups)
  add_characteristics(current_rows, cached_rows, doctor_rows,
                      min(current_years), verbose) |>
    count_by_characteristic() |>
    dplyr::filter(.data$characteristic != "Specialty") |>
    dplyr::mutate(characteristic = stringr::str_replace(
      .data$characteristic, "in 2013", paste("in", min(current_years))
    )) |>
    hide_small_cells() |>
    dplyr::rename(n_generalists = "n_kept", n_urogynecologists =
                    "n_not_visible", pct_generalists = "pct_kept") |>
    dplyr::mutate(characteristic = stringr::str_replace(
      .data$characteristic, "at baseline", "now"
    ))
}

#' @noRd
build_generalist_cohort <- function(input_paths, verbose = TRUE) {
  cached_rows <- read_cached_rows(input_paths$cache, verbose) |>
    dplyr::filter(.data$puf_year <= 2023)
  assertthat::assert_that(
    "Rndrng_Prvdr_RUCA" %in% names(cached_rows),
    msg = "The provider-year cache has no RUCA column, so rural is unknown."
  )
  surgeon_rows <- flag_likely_assistants(cached_rows, 0.25, verbose) |>
    dplyr::filter(!.data$is_likely_assistant)
  cohort_volume <- classify_cohort(load_study_code(input_paths$repo),
                                   surgeon_rows, input_paths)$provider_volume
  list(
    surgeon_rows = surgeon_rows, cohort_volume = cohort_volume,
    outcome_rows = define_persistence(cohort_volume, 2013:2014, 2022:2023,
                                      verbose)
  )
}

#' Run the analysis of generalists who stayed visible
#'
#' @param input_paths Named list as in [run_sling_update()], plus
#'   `doctor_archives`, the folder of unzipped Medicare doctor files.
#' @param step "check" (inputs and how often each characteristic is known, no
#'   comparison), "trial" (150 physicians) or "full".
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Named list of tibbles, each also written as a CSV in the
#'   `generalists` subfolder of `tables_folder`.
#'
#' @importFrom purrr iwalk
#' @importFrom dplyr filter mutate distinct
#' @importFrom assertthat assert_that
#'
#' @examples
#' \dontrun{
#' study_inputs <- list(
#'   repo = "~/sling-volume-patterns", cache = "data/cache/puf_merged.rds",
#'   raw_folder = "data/raw", abog = "abog.csv", abu = "abu.csv",
#'   certyear = "certyear.csv", work_folder = "work",
#'   tables_folder = "tables", doctor_archives = "doctor_files"
#' )
#' # 1. Inputs only
#' run_generalist_analysis(
#'   input_paths = study_inputs, step = "check", verbose = TRUE
#' )
#' # 2. Smoke test
#' run_generalist_analysis(
#'   input_paths = study_inputs, step = "trial", verbose = TRUE
#' )
#' # 3. Everything, quietly
#' run_generalist_analysis(
#'   input_paths = study_inputs, step = "full", verbose = FALSE
#' )$risk_ratios
#' }
#' @export
run_generalist_analysis <- function(input_paths,
                                    step = c("check", "trial", "full"),
                                    verbose = TRUE) {
  step <- match.arg(step)
  check_verbose(verbose)
  check_update_inputs(input_paths, verbose)
  # Phase 1: cohort, without rows that look like assistants
  generalist_cohort <- build_generalist_cohort(input_paths, verbose)
  surgeon_rows <- generalist_cohort$surgeon_rows
  cohort_volume <- generalist_cohort$cohort_volume
  outcome_rows <- generalist_cohort$outcome_rows
  if (step == "trial") {
    outcome_rows <- dplyr::slice_head(outcome_rows, n = 150)
    cohort_volume <- dplyr::filter(
      cohort_volume, .data$Rndrng_NPI %in% outcome_rows$Rndrng_NPI
    )
  }

  # Phase 2: characteristics
  doctor_rows <- read_doctor_archives(
    input_paths$doctor_archives, unique(cohort_volume$Rndrng_NPI), verbose
  )
  described_rows <- add_characteristics(outcome_rows, surgeon_rows,
                                        doctor_rows, 2013, verbose)
  capture_rows <- summarise_capture(described_rows, 10, verbose)
  generalist_tables <- list(
    capture = capture_rows,
    precision = expected_precision(
      nrow(described_rows), c(0.15, 0.25, 0.35), c(0.1, 0.2, 0.4), 0.8, verbose
    )
  )
  if (step == "check") {
    return(invisible(generalist_tables))
  }

  # Phase 3: counts and models
  generalist_tables$counts <- count_by_characteristic(described_rows) |>
    hide_small_cells()
  generalist_tables$risk_ratios <- fit_persistence_models(
    described_rows, 0.95, verbose
  ) |>
    mark_readable(capture_rows)
  if (step == "full") {
    all_generalists <- cohort_volume |>
      dplyr::filter(.data$specialty_group %in% generalist_groups) |>
      dplyr::distinct(.data$Rndrng_NPI, .keep_all = TRUE) |>
      dplyr::transmute(.data$Rndrng_NPI, .data$specialty_group,
                       baseline_volume = .data$annual_sling_count,
                       kept_visible = TRUE) |>
      add_characteristics(surgeon_rows, doctor_rows, 2013, verbose)
    generalist_tables$two_year_risk_ratios <- fit_two_year_model(
      build_two_year_rows(cohort_volume, 2023, verbose), all_generalists,
      0.95, verbose
    )
    generalist_tables$current_surgeons <- describe_current_surgeons(
      cohort_volume, surgeon_rows, doctor_rows, 2022:2023, verbose
    )
    # sensitivity: visible in 2023 itself, not in either of two years
    strict_rows <- define_persistence(cohort_volume, 2013:2014, 2023, verbose)
    generalist_tables$risk_ratios_2023_only <- fit_persistence_models(
      add_characteristics(strict_rows, surgeon_rows, doctor_rows, 2013,
                          verbose), 0.95, verbose
    )
  }

  # Phase 4: write
  tables_folder <- file.path(input_paths$tables_folder, "generalists",
                             if (step == "trial") "trial" else "")
  purrr::iwalk(generalist_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the generalist ", step, " step", verbose = verbose)
  generalist_tables
}
