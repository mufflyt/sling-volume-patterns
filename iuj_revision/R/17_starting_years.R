# Does being seen in one or both starting years explain the difference?
# Definitions follow Part 5 of GENERALIST_PLAN.md.

starting_years_models <- c(adjusted = "Volume and years seen",
                           restricted = "Seen in both years, volume")

#' @noRd
add_baseline_years_seen <- function(traced_rows, cohort_volume,
                                    baseline_years = 2013:2014) {
  # any group counts, because a change of group is not an absence
  years_seen <- cohort_volume |>
    dplyr::filter(.data$puf_year %in% baseline_years) |>
    dplyr::summarise(
      baseline_years_seen = dplyr::n_distinct(.data$puf_year),
      .by = "Rndrng_NPI"
    )
  dplyr::left_join(traced_rows, years_seen, by = "Rndrng_NPI",
                   relationship = "one-to-one")
}

#' @noRd
count_starting_years <- function(traced_rows) {
  traced_rows |>
    dplyr::mutate(
      physician_group = label_group(.data$is_urogynecologist),
      starting_years = ifelse(.data$baseline_years_seen == 2,
                              "Seen in 2013 and 2014", "Seen in one year only")
    ) |>
    dplyr::summarise(
      n_physicians = dplyr::n(),
      median_baseline_volume = stats::median(.data$baseline_volume),
      n_visible = sum(.data$kept_visible),
      n_not_visible = sum(!.data$kept_visible),
      .by = c("physician_group", "starting_years")
    ) |>
    dplyr::arrange(.data$physician_group, .data$starting_years) |>
    dplyr::mutate(pct_visible = sprintf("%.1f", 100 * .data$n_visible /
                                          .data$n_physicians)) |>
    dplyr::group_split(.data$physician_group) |>
    purrr::map(hide_small_table,
               split_columns = c("n_visible", "n_not_visible")) |>
    dplyr::bind_rows() |>
    dplyr::mutate(
      pct_visible = ifelse(.data$n_visible %in% c("<11", "hidden"), "hidden",
                           .data$pct_visible),
      n_physicians = ifelse(.data$n_physicians < 11, "<11",
                            as.character(.data$n_physicians))
    )
}

#' @noRd
fit_starting_years <- function(traced_rows, conf_level = 0.95,
                               verbose = TRUE) {
  assertthat::assert_that(
    all(traced_rows$baseline_years_seen %in% 1:2),
    msg = "Each physician must be seen in 1 or 2 starting years."
  )
  is_obgyn <- traced_rows$training == "OB/GYN"
  comparisons <- list(
    "Everyone" = rep(TRUE, nrow(traced_rows)),
    certified = is_obgyn & (!traced_rows$is_urogynecologist |
                              traced_rows$certified_by_baseline %in% TRUE)
  )
  names(comparisons)[2] <- certified_comparison
  by_volume <- paste("is_urogynecologist +",
                     "splines::ns(log2(baseline_volume), df = 3)")
  people <- "+ years_since_graduation + is_female"
  models <- tibble::tribble(
    ~model, ~right_side, ~n_terms, ~both_years_only,
    main_model, by_volume, 4, FALSE,
    starting_years_models[["adjusted"]], paste(by_volume, "+ seen_twice"), 5,
    FALSE,
    "Volume, years seen, graduation and sex",
    paste(by_volume, "+ seen_twice", people), 7, FALSE,
    starting_years_models[["restricted"]], by_volume, 4, TRUE,
    "Seen in both years, volume, graduation and sex",
    paste(by_volume, people), 6, TRUE
  )
  described_rows <- dplyr::mutate(
    traced_rows, has_outcome = .data$kept_visible,
    is_female = as.integer(.data$sex == "Female"),
    seen_twice = as.integer(.data$baseline_years_seen == 2)
  )
  starting_ratios <- purrr::imap(comparisons, function(is_compared, comparison) {
    purrr::pmap(models, function(model, right_side, n_terms, both_years_only) {
      model_rows <- dplyr::filter(
        described_rows, is_compared,
        !both_years_only | .data$baseline_years_seen == 2
      )
      if (stringr::str_detect(right_side, "is_female")) {
        model_rows <- tidyr::drop_na(
          model_rows, dplyr::all_of(c("years_since_graduation", "is_female"))
        )
      }
      no_contrast <- stringr::str_detect(right_side, "seen_twice") &&
        dplyr::n_distinct(model_rows$seen_twice) < 2
      fitted_ratio <- if (no_contrast) {
        tibble::tibble(risk_ratio = NA_real_, conf_low = NA_real_,
                       conf_high = NA_real_, p_value = NA_real_,
                       note = "Everyone was seen equally often")
      } else {
        fit_one_group_ratio(model_rows, right_side, n_terms, conf_level)
      }
      dplyr::mutate(fitted_ratio, comparison = comparison, model = model,
                    n_physicians = nrow(model_rows), .before = 1)
    })
  }) |>
    purrr::list_flatten() |>
    dplyr::bind_rows()
  log_table(starting_ratios, "By starting years", verbose)
}

#' @noRd
read_starting_years <- function(starting_ratios) {
  # the wording was fixed in the plan, before any result
  low_ends <- starting_ratios |>
    dplyr::filter(.data$comparison == "Everyone",
                  .data$model %in% starting_years_models) |>
    dplyr::pull("conf_low")
  difference_remains <- length(low_ends) == 2 &&
    all(!is.na(low_ends)) && all(low_ends > 1)
  tibble::tibble(
    difference_remains = difference_remains,
    reading = ifelse(
      difference_remains,
      "The difference remains after accounting for the starting years",
      paste("Steadier sling work at the start may explain part of the",
            "difference")
    )
  )
}

#' @noRd
check_known_ratio <- function(risk_ratios, known_ratio, verbose = TRUE) {
  # same people, same model: the main result must come out as reported
  found_ratio <- risk_ratios |>
    dplyr::filter(.data$comparison == "Everyone",
                  .data$outcome == main_outcome, .data$model == main_model) |>
    dplyr::select("risk_ratio", "conf_low", "conf_high") |>
    unlist(use.names = FALSE) |>
    round(2)
  assertthat::assert_that(
    isTRUE(all.equal(found_ratio, known_ratio)),
    msg = paste0("Stop. The main ratio is ",
                 paste(found_ratio, collapse = ", "),
                 ", not the one already reported (",
                 paste(known_ratio, collapse = ", "), ")")
  )
  log_step("The main ratio matches the one already reported",
           verbose = verbose)
  invisible(risk_ratios)
}
