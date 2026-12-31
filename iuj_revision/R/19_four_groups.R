# Shows general urologists, general OB/GYNs, and urogynecologists of each board
# separately. The first part reads saved group totals. The second part needs
# physician rows and runs only where the Medicare files are.
# "Trained in urology" means certified in urogynecology through the American
# Board of Urology. A urologist with fellowship training but without that
# certification is a general urologist here.

four_group_names <- c("Urogynecologists, OB/GYN-trained",
                      "Urogynecologists, urology-trained",
                      "General urologists", "General OB/GYNs")
four_group_specialties <- c("URPS (OB/GYN)", "URPS (urology)", "Urology",
                            "General OB/GYN")
four_group_colors <- stats::setNames(
  c("#257de0", "#f47230", "#00b894", "#f2a600"), four_group_names
)

# ---- From saved group totals ----

#' @noRd
name_four_groups <- function(specialty) {
  dplyr::coalesce(four_group_names[match(specialty, four_group_specialties)],
                  "Minimally invasive gynecologic surgery")
}

#' @noRd
recover_followup_counts <- function(followup_groups, followup_ratios,
                                    generalist_counts, n_visible_certified,
                                    verbose = TRUE) {
  # within one board: unadjusted ratio = (x / n certified) / (known share of
  # generalists), so x is exact and must be a whole number
  check_table(followup_groups, c("physician_group", "training", "n_physicians"),
              c("physician_group", "training"), "Follow-up groups")
  check_table(followup_ratios, c("comparison", "model", "risk_ratio"),
              c("comparison", "model"), "Follow-up ratios")
  check_table(generalist_counts,
              c("training", "n_physicians", "n_slings_visible_again"),
              "training", "Generalists by board")
  certified_counts <- followup_groups |>
    dplyr::filter(.data$physician_group == "Urogynecologists") |>
    dplyr::select("training", n_certified = "n_physicians") |>
    dplyr::inner_join(generalist_counts, by = "training",
                      relationship = "one-to-one") |>
    dplyr::mutate(comparison = ifelse(.data$training == "Urology",
                                      "Trained in urology",
                                      "Trained in OB/GYN")) |>
    dplyr::inner_join(
      dplyr::filter(followup_ratios, .data$model == "Not adjusted") |>
        dplyr::select("comparison", "risk_ratio"),
      by = "comparison", relationship = "one-to-one"
    ) |>
    dplyr::mutate(n_exact = .data$risk_ratio * .data$n_certified *
                    .data$n_slings_visible_again / .data$n_physicians)
  assertthat::assert_that(
    nrow(certified_counts) == 2,
    all(abs(certified_counts$n_exact - round(certified_counts$n_exact)) < 1e-4),
    msg = "Stop. A saved ratio does not give a whole number of physicians."
  )
  assertthat::assert_that(
    sum(round(certified_counts$n_exact)) == n_visible_certified,
    msg = "Stop. The two boards do not add up to the known total."
  )
  followup_counts <- dplyr::bind_rows(
    dplyr::transmute(certified_counts, .data$training, certified = TRUE,
                     n_physicians = .data$n_certified,
                     n_visible = round(.data$n_exact)),
    dplyr::transmute(generalist_counts, .data$training, certified = FALSE,
                     .data$n_physicians,
                     n_visible = .data$n_slings_visible_again)
  ) |>
    dplyr::mutate(surgeon_group = dplyr::case_when(
      .data$certified & .data$training == "OB/GYN" ~ four_group_names[1],
      .data$certified ~ four_group_names[2],
      .data$training == "Urology" ~ four_group_names[3],
      TRUE ~ four_group_names[4]
    )) |>
    dplyr::arrange(match(.data$surgeon_group, four_group_names)) |>
    dplyr::transmute(.data$surgeon_group, .data$n_physicians, .data$n_visible,
                     n_not_visible = .data$n_physicians - .data$n_visible,
                     pct_visible = 100 * .data$n_visible / .data$n_physicians)
  stop_if_small(c(followup_counts$n_visible, followup_counts$n_not_visible),
                "The follow-up by board")
  log_table(followup_counts, "Followed physicians, four groups", verbose)
  followup_counts
}

#' @noRd
summarise_group_change <- function(annual_volume, first_year = 2013,
                                   last_year = 2023, verbose = TRUE) {
  check_table(annual_volume,
              c("year", "specialty", "n_services", "n_surgeons"),
              c("year", "specialty"), "Yearly volume")
  pick_year <- function(wanted_year, suffix) {
    annual_volume |>
      dplyr::filter(.data$year == wanted_year) |>
      dplyr::transmute(.data$specialty, services = .data$n_services,
                       surgeons = .data$n_surgeons,
                       share = 100 * .data$n_services / sum(.data$n_services)) |>
      dplyr::rename_with(function(old) paste0(old, "_", suffix), -"specialty")
  }
  group_change <- dplyr::inner_join(
    pick_year(first_year, "first"), pick_year(last_year, "last"),
    by = "specialty", relationship = "one-to-one"
  ) |>
    dplyr::mutate(
      surgeon_group = name_four_groups(.data$specialty),
      pct_change_services =
        100 * (.data$services_last / .data$services_first - 1),
      pct_change_surgeons =
        100 * (.data$surgeons_last / .data$surgeons_first - 1)
    ) |>
    dplyr::arrange(match(.data$surgeon_group, four_group_names)) |>
    dplyr::select("surgeon_group", dplyr::everything(), -"specialty")
  log_table(group_change, "Change by group", verbose)
}

#' @noRd
compare_board_ratios <- function(followup_ratios, wanted_model,
                                 verbose = TRUE) {
  # no physician is in both boards, so the two estimates are independent
  board_rows <- followup_ratios |>
    dplyr::filter(.data$model == wanted_model,
                  .data$comparison %in% c("Trained in OB/GYN",
                                          "Trained in urology")) |>
    dplyr::arrange(.data$comparison) |>
    dplyr::mutate(standard_error = log(.data$conf_high / .data$conf_low) /
                    (2 * stats::qnorm(0.975)))
  assertthat::assert_that(nrow(board_rows) == 2,
                          msg = "Need one ratio for each board.")
  log_gap <- diff(log(board_rows$risk_ratio))
  gap_error <- sqrt(sum(board_rows$standard_error^2))
  log_table(tibble::tibble(
    model = wanted_model, ratio_of_ratios = exp(log_gap),
    conf_low = exp(log_gap - stats::qnorm(0.975) * gap_error),
    conf_high = exp(log_gap + stats::qnorm(0.975) * gap_error),
    p_value = 2 * stats::pnorm(-abs(log_gap / gap_error))
  ), "Urology against OB/GYN board, ratio of risk ratios", verbose)
}

#' @noRd
bound_group_shares <- function(annual_volume, national_volume, verbose = TRUE) {
  national_totals <- national_volume |>
    dplyr::summarise(national_services = sum(.data$n_services), .by = "year")
  group_limits <- annual_volume |>
    dplyr::mutate(cohort_services = sum(.data$n_services), .by = "year") |>
    dplyr::inner_join(national_totals, by = "year",
                      relationship = "many-to-one") |>
    dplyr::transmute(
      .data$year, surgeon_group = name_four_groups(.data$specialty),
      observed_pct = 100 * .data$n_services / .data$cohort_services,
      lowest_pct = 100 * .data$n_services / .data$national_services,
      highest_pct = 100 * (.data$n_services + .data$national_services -
                             .data$cohort_services) / .data$national_services
    )
  log_table(dplyr::filter(group_limits, .data$year %in% c(2013, 2023)),
            "Possible national shares by group", verbose)
  group_limits
}

#' @noRd
fit_group_trends <- function(annual_volume, enrollment, group_gini,
                             verbose = TRUE) {
  # the models of the main analysis, one group at a time
  fit_one <- function(group_rows, group_key) {
    rate_trend <- group_rows |>
      dplyr::inner_join(enrollment, by = "year", relationship = "one-to-one") |>
      dplyr::transmute(.data$year, .data$n_services,
                       female_ffs_beneficiaries = .data$female_ffs_partB) |>
      fit_rate_trend(verbose = FALSE)
    gini_term <- coefficient_interval(
      stats::lm(gini ~ year, data = dplyr::filter(
        group_gini, .data$specialty == group_key$specialty
      )), "year", 0.95
    )
    tibble::tibble(
      surgeon_group = name_four_groups(group_key$specialty),
      rate_ratio = rate_trend$rate_ratio, rate_low = rate_trend$conf_low,
      rate_high = rate_trend$conf_high, rate_p = rate_trend$p_value,
      gini_decade = 10 * gini_term$estimate, gini_low = 10 * gini_term$low,
      gini_high = 10 * gini_term$high, gini_p = gini_term$p
    )
  }
  annual_volume |>
    dplyr::filter(.data$specialty %in% four_group_specialties) |>
    dplyr::group_by(.data$specialty) |>
    dplyr::group_map(fit_one) |>
    dplyr::bind_rows() |>
    dplyr::arrange(match(.data$surgeon_group, four_group_names)) |>
    log_table("Rate and Gini trends by group", verbose)
}

# ---- From physician rows, where the Medicare files are ----

#' @noRd
add_four_groups <- function(traced_rows) {
  traced_rows |>
    dplyr::mutate(
      surgeon_group = factor(dplyr::case_when(
        .data$is_urogynecologist & .data$training == "OB/GYN" ~
          four_group_names[1],
        .data$is_urogynecologist ~ four_group_names[2],
        .data$training == "Urology" ~ four_group_names[3],
        TRUE ~ four_group_names[4]
      ), four_group_names),
      certification = label_group(.data$is_urogynecologist),
      volume_band = as.character(cut(
        .data$baseline_volume, c(-Inf, 15, 20, Inf),
        c("11 to 14", "15 to 19", "20 or more"), right = FALSE
      )),
      years_seen = ifelse(.data$baseline_years_seen == 2,
                          "Seen in 2013 and 2014", "Seen in one year only")
    )
}

#' @noRd
check_four_group_counts <- function(followed_rows, known_counts,
                                    verbose = TRUE) {
  found_counts <- as.integer(table(
    followed_rows$surgeon_group[followed_rows$kept_visible]
  ))
  assertthat::assert_that(
    identical(found_counts, as.integer(known_counts)),
    msg = paste0("Stop. Slings visible again by group: ",
                 paste(found_counts, collapse = ", "),
                 ", not the counts already reported (",
                 paste(known_counts, collapse = ", "), ")")
  )
  log_step("The four groups match the counts already reported",
           verbose = verbose)
  invisible(followed_rows)
}

#' @noRd
hide_with_other_board <- function(split_rows, value_columns, smallest = 11) {
  # the pooled count of each row is public, so a small cell in one board is
  # hidden in both, and never in one row alone, because the totals are public
  row_keys <- split_rows$split_value
  is_small <- purrr::map(value_columns, function(column) {
    split_rows[[column]] > 0 & split_rows[[column]] < smallest
  }) |>
    purrr::reduce(`|`)
  hidden_keys <- unique(row_keys[is_small])
  if (length(hidden_keys) == 1 && dplyr::n_distinct(row_keys) > 1) {
    open_sizes <- split_rows |>
      dplyr::filter(!.data$split_value %in% hidden_keys) |>
      dplyr::summarise(n_row = sum(dplyr::pick(dplyr::all_of(value_columns))),
                       .by = "split_value")
    hidden_keys <- c(hidden_keys,
                     open_sizes$split_value[which.min(open_sizes$n_row)])
  }
  dplyr::mutate(split_rows, dplyr::across(
    dplyr::all_of(value_columns),
    function(values) ifelse(.data$split_value %in% hidden_keys, "hidden",
                            as.character(values))
  ))
}

#' @noRd
split_followup_counts <- function(followed_rows, split_column) {
  followed_rows |>
    dplyr::mutate(split_value = .data[[split_column]]) |>
    dplyr::summarise(
      n_visible = sum(.data$kept_visible),
      n_not_visible = sum(!.data$kept_visible),
      .by = c("certification", "surgeon_group", "split_value")
    ) |>
    tidyr::complete(
      tidyr::nesting(certification, surgeon_group),
      split_value,
      fill = list(n_visible = 0, n_not_visible = 0)
    ) |>
    dplyr::mutate(
      n_physicians = .data$n_visible + .data$n_not_visible,
      pct_visible = 100 * .data$n_visible / .data$n_physicians
    ) |>
    dplyr::arrange(.data$surgeon_group, .data$split_value) |>
    dplyr::group_split(.data$certification) |>
    purrr::map(hide_with_other_board, c("n_visible", "n_not_visible")) |>
    dplyr::bind_rows() |>
    dplyr::mutate(
      split_by = split_column, surgeon_group = as.character(.data$surgeon_group),
      n_physicians = ifelse(.data$n_visible == "hidden", "hidden",
                            as.character(.data$n_physicians)),
      pct_visible = ifelse(.data$n_visible == "hidden", "hidden",
                           sprintf("%.1f", .data$pct_visible))
    )
}

#' @noRd
split_last_counts <- function(cohort_volume, status_rows) {
  # generalists who still bill: how close was the last visible count to 11?
  last_rows <- cohort_volume |>
    dplyr::semi_join(dplyr::filter(
      status_rows, !.data$is_urogynecologist,
      .data$practice_status == status_levels[2]
    ), by = "Rndrng_NPI") |>
    dplyr::slice_max(.data$puf_year, n = 1, by = "Rndrng_NPI") |>
    dplyr::inner_join(dplyr::select(status_rows, "Rndrng_NPI", "training"),
                      by = "Rndrng_NPI", relationship = "one-to-one") |>
    dplyr::summarise(
      n_11_to_14 = sum(.data$annual_sling_count < 15),
      n_15_or_more = sum(.data$annual_sling_count >= 15), .by = "training"
    )
  # the pooled split is public, so both boards are shown or neither
  any_small <- any(unlist(last_rows[c("n_11_to_14", "n_15_or_more")]) < 11)
  dplyr::mutate(last_rows, dplyr::across(
    c("n_11_to_14", "n_15_or_more"),
    function(values) if (any_small) "hidden" else as.character(values)
  ))
}

#' @noRd
fit_four_groups <- function(followed_rows, conf_level = 0.95, verbose = TRUE) {
  # OB/GYN-trained urogynecologists are the reference, the largest group
  volume_curve <- "splines::ns(log2(baseline_volume), df = 3)"
  models <- tibble::tribble(
    ~model, ~physicians, ~right_side, ~n_terms, ~both_years_only,
    "Not adjusted", "Everyone", "surgeon_group", 3, FALSE,
    "Baseline volume", "Everyone", paste("surgeon_group +", volume_curve), 6,
    FALSE,
    "Volume and years seen", "Everyone",
    paste("surgeon_group +", volume_curve, "+ years_seen"), 7, FALSE,
    "Baseline volume", "Seen in both years",
    paste("surgeon_group +", volume_curve), 6, TRUE
  )
  critical_z <- stats::qnorm(1 - (1 - conf_level) / 2)
  four_group_ratios <- purrr::pmap(models, function(model, physicians,
                                                    right_side, n_terms,
                                                    both_years_only) {
    model_rows <- dplyr::filter(
      followed_rows, !both_years_only | .data$baseline_years_seen == 2
    )
    outcome_table <- table(model_rows$surgeon_group, model_rows$kept_visible)
    n_smallest <- min(outcome_table)
    blank_rows <- tibble::tibble(
      model = model, physicians = physicians,
      surgeon_group = four_group_names[-1], n_physicians = nrow(model_rows),
      n_outcomes_smallest_group = n_smallest, risk_ratio = NA_real_,
      conf_low = NA_real_, conf_high = NA_real_, note = "Too few outcomes"
    )
    n_rarer <- min(colSums(outcome_table))
    if (ncol(outcome_table) < 2 || n_smallest < 10 ||
        n_rarer < 10 * n_terms) {
      return(blank_rows)
    }
    fitted_model <- stats::glm(
      stats::as.formula(paste("as.integer(kept_visible) ~", right_side)),
      family = stats::poisson(), data = model_rows
    )
    robust_test <- lmtest::coeftest(
      fitted_model, vcov. = sandwich::vcovHC(fitted_model, type = "HC1")
    )[paste0("surgeon_group", four_group_names[-1]), , drop = FALSE]
    dplyr::mutate(
      blank_rows, risk_ratio = exp(unname(robust_test[, 1])),
      conf_low = exp(unname(robust_test[, 1] - critical_z * robust_test[, 2])),
      conf_high = exp(unname(robust_test[, 1] + critical_z * robust_test[, 2])),
      note = ""
    )
  }) |>
    dplyr::bind_rows() |>
    # a smallest count under 11 must not leave the computer
    dplyr::mutate(n_outcomes_smallest_group = ifelse(
      .data$n_outcomes_smallest_group < 11, "<11",
      as.character(.data$n_outcomes_smallest_group)
    ))
  log_table(four_group_ratios, "Four groups, slings visible again", verbose)
}

#' @noRd
fit_generalists_by_board <- function(followed_rows, conf_level = 0.95,
                                     verbose = TRUE) {
  # 39 outcomes in each board carry two characteristics, not five
  critical_z <- stats::qnorm(1 - (1 - conf_level) / 2)
  followed_rows |>
    dplyr::filter(!.data$is_urogynecologist,
                  !is.na(.data$years_since_graduation)) |>
    dplyr::group_by(.data$training) |>
    dplyr::group_map(function(board_rows, board_key) {
      board_rows <- dplyr::mutate(
        board_rows, decades = .data$years_since_graduation / 10,
        doublings = log2(.data$baseline_volume)
      )
      if (min(table(factor(board_rows$kept_visible, c(TRUE, FALSE)))) < 20) {
        return(tibble::tibble(training = board_key$training,
                              characteristic = NA_character_,
                              note = "Too few outcomes"))
      }
      fitted_model <- stats::glm(
        as.integer(kept_visible) ~ decades + doublings,
        family = stats::poisson(), data = board_rows
      )
      robust_test <- lmtest::coeftest(
        fitted_model, vcov. = sandwich::vcovHC(fitted_model, type = "HC1")
      )[c("decades", "doublings"), ]
      tibble::tibble(
        training = board_key$training,
        characteristic = c("Years since graduation, per 10",
                           "Baseline volume, per doubling"),
        n_physicians = nrow(board_rows),
        risk_ratio = exp(unname(robust_test[, 1])),
        conf_low = exp(unname(robust_test[, 1] -
                                critical_z * robust_test[, 2])),
        conf_high = exp(unname(robust_test[, 1] +
                                 critical_z * robust_test[, 2])), note = ""
      )
    }) |>
    dplyr::bind_rows() |>
    log_table("Generalists by board", verbose)
}

#' @noRd
build_four_group_tables <- function(followed_rows, cohort_volume,
                                    known_counts = NULL, verbose = TRUE) {
  four_rows <- add_four_groups(followed_rows)
  if (!is.null(known_counts)) {
    check_four_group_counts(four_rows, known_counts, verbose)
  }
  list(
    four_groups_counts = purrr::map(
      c("volume_band", "years_seen"),
      function(split_column) split_followup_counts(four_rows, split_column)
    ) |>
      dplyr::bind_rows(),
    four_groups_ratios = fit_four_groups(four_rows, 0.95, verbose),
    four_groups_last_counts = split_last_counts(cohort_volume, four_rows),
    four_groups_generalist_ratios = fit_generalists_by_board(four_rows, 0.95,
                                                             verbose)
  )
}

#' @noRd
hide_work_by_board <- function(work_counts, smallest = 11) {
  # the pooled percent of each kind of work is public, so when one specialty's
  # count is small, on either side, both specialties are hidden
  work_counts |>
    dplyr::mutate(
      any_small = any((.data$n > 0 & .data$n < smallest) |
                        (.data$n_group - .data$n > 0 &
                           .data$n_group - .data$n < smallest)),
      .by = c("kind_of_work", "years")
    ) |>
    dplyr::mutate(
      pct = ifelse(.data$any_small, "hidden",
                   sprintf("%.1f", 100 * .data$n / .data$n_group)),
      n = ifelse(.data$any_small, "hidden", as.character(.data$n))
    ) |>
    dplyr::select(-"any_small")
}

#' @noRd
split_work_by_board <- function(connection, status_rows, verbose = TRUE) {
  # generalists who still bill Medicare but have no visible slings
  still_billing <- status_rows |>
    dplyr::filter(!.data$is_urogynecologist,
                  .data$practice_status == status_levels[2]) |>
    dplyr::select("Rndrng_NPI", "training")
  board_sizes <- dplyr::count(still_billing, .data$training, name = "n_group")
  purrr::map(list(2013:2014, 2022:2023), function(years) {
    read_kinds_of_work(connection, still_billing$Rndrng_NPI, years, verbose) |>
      dplyr::inner_join(still_billing, by = "Rndrng_NPI",
                        relationship = "many-to-one") |>
      dplyr::count(.data$training, .data$kind_of_work) |>
      tidyr::complete(training = board_sizes$training,
                      kind_of_work = names(work_codes), fill = list(n = 0)) |>
      dplyr::mutate(years = paste(range(years), collapse = " to "))
  }) |>
    dplyr::bind_rows() |>
    dplyr::inner_join(board_sizes, by = "training",
                      relationship = "many-to-one") |>
    hide_work_by_board()
}

#' @noRd
name_board_groups <- function(provider_type, on_obgyn_list, on_urology_list) {
  # the paper's own rule: the OB/GYN board's list counts only when Medicare
  # lists the physician as an OB/GYN that year; the urology board's list always
  is_obgyn <- stringr::str_detect(provider_type, "^Obstetrics.*Gyn")
  dplyr::case_when(
    is_obgyn & on_obgyn_list ~ four_group_names[1],
    on_urology_list ~ four_group_names[2],
    is_obgyn ~ four_group_names[4], TRUE ~ four_group_names[3]
  )
}

#' @noRd
count_active_urogynecologists <- function(connection, input_paths,
                                          cohort_volume, count_year = 2023,
                                          verbose = TRUE) {
  # how many urogynecologists were in the Medicare files at all, and how many
  # had visible slings, with the groups of the paper's figures
  read_list <- function(list_path) {
    readr::read_csv(list_path, col_types = readr::cols(
      .default = readr::col_character()
    ))
  }
  obgyn_ids <- read_list(input_paths$abog) |>
    dplyr::filter(stringr::str_detect(.data$subspecialty, stringr::regex(
      "female pelvic medicine|reconstructive surgery", ignore_case = TRUE
    ))) |>
    dplyr::pull("npi")
  urology_ids <- read_list(input_paths$abu)$npi
  year_cohort <- dplyr::filter(cohort_volume, .data$puf_year == count_year)
  figure_counts <- year_cohort |>
    dplyr::filter(.data$specialty_group %in% four_group_specialties[1:2]) |>
    dplyr::summarise(n_in_figure = dplyr::n_distinct(.data$Rndrng_NPI),
                     .by = "specialty_group") |>
    dplyr::transmute(surgeon_group = name_four_groups(.data$specialty_group),
                     .data$n_in_figure)
  active_rows <- read_active_physicians(
    connection, count_year, c(obgyn_ids, urology_ids), verbose, keep_type = TRUE
  )
  if (isTRUE(input_paths$keep_all_physicians)) {
    active_rows <- dplyr::bind_rows(active_rows, read_missed_active(
      connection, count_year, obgyn_ids, urology_ids, verbose
    ))
  }
  active_counts <- active_rows |>
    dplyr::mutate(
      surgeon_group = name_board_groups(
        .data$provider_type, .data$physician_id %in% obgyn_ids,
        .data$physician_id %in% urology_ids
      ),
      has_slings = .data$physician_id %in% year_cohort$Rndrng_NPI
    ) |>
    dplyr::filter(.data$surgeon_group %in% four_group_names[1:2]) |>
    dplyr::summarise(n_in_files = dplyr::n(),
                     n_with_slings = sum(.data$has_slings),
                     .by = "surgeon_group") |>
    dplyr::left_join(figure_counts, by = "surgeon_group",
                     relationship = "one-to-one") |>
    dplyr::mutate(
      year = count_year,
      pct_with_slings = sprintf("%.1f", 100 * .data$n_with_slings /
                                  .data$n_in_files),
      is_small = .data$n_with_slings < 11 |
        .data$n_in_files - .data$n_with_slings < 11,
      dplyr::across(c("n_in_files", "n_with_slings", "pct_with_slings",
                      "n_in_figure"),
                    function(values) ifelse(.data$is_small, "hidden",
                                            as.character(values)))
    ) |>
    dplyr::select(-"is_small")
  log_table(active_counts, "Urogynecologists in the Medicare files", verbose)
}

#' @noRd
stop_on_columns <- function(found_columns, wanted_columns, source_name) {
  # never guess at a name: say what is missing and what is there
  absent_columns <- setdiff(tolower(wanted_columns), tolower(found_columns))
  assertthat::assert_that(
    length(absent_columns) == 0,
    msg = paste0("Stop. ", source_name, " has no column ",
                 paste(absent_columns, collapse = ", "), ". It has: ",
                 paste(found_columns, collapse = ", "))
  )
  invisible(found_columns)
}

#' @noRd
check_four_group_columns <- function(connection, input_paths, verbose = TRUE) {
  # every column the four-group tables use, before any counting starts
  list_columns <- function(list_path) {
    names(readr::read_csv(list_path, n_max = 0, show_col_types = FALSE))
  }
  stop_on_columns(list_columns(input_paths$abog), c("npi", "subspecialty"),
                  "The OB/GYN board's list")
  stop_on_columns(list_columns(input_paths$abu), "npi",
                  "The urology board's list")
  check_tables <- function(kind, years, wanted_columns) {
    purrr::walk(find_year_tables(connection, kind, years)$table_name,
                function(table_name) {
      field_names <- DBI::dbListFields(connection, table_name)
      stop_on_columns(field_names, wanted_columns, table_name)
      assertthat::assert_that(
        sum(tolower(field_names) %in% c("npi", "rndrng_npi")) == 1,
        msg = paste0("Stop. ", table_name, " has no single NPI column. ",
                     "It has: ", paste(field_names, collapse = ", "))
      )
    })
  }
  check_tables("part_b", 2023, c("Rndrng_Prvdr_Type", "Tot_Benes"))
  check_tables("service", c(2013, 2014, 2022, 2023), "HCPCS_Cd")
  log_step("Columns for the four groups are all there", verbose = verbose)
  invisible(TRUE)
}
