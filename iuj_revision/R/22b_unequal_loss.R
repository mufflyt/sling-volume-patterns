# MEDICARE_ADVANTAGE_PLAN.md: how much more would generalists have to lose to
# Medicare Advantage than urogynecologists for that to create the whole rise?

unequal_approaches <- cut_off_approaches[1:2]

#' @noRd
kept_with_difference <- function(kept_urogynecologist, plan_share,
                                 difference) {
  # both groups start at the same plan share, so only the later shares count
  general_share <- plan_share + difference
  assertthat::assert_that(all(general_share < 100),
                          msg = "The plan share must stay under 100%")
  kept_urogynecologist * (100 - general_share) / (100 - plan_share)
}

#' @noRd
implied_plan_share <- function(kept_urogynecologist, kept_general,
                               plan_share) {
  100 - (100 - plan_share) * kept_general / kept_urogynecologist
}

#' @noRd
fit_groups <- function(first_rows, times = rep(1, nrow(first_rows))) {
  # one fit for each group, used again for every loss
  split(seq_len(nrow(first_rows)), first_rows$surgeon_group) |>
    purrr::map(function(positions) {
      in_use <- positions[times[positions] > 0]
      if (length(in_use) == 0) return(NULL)
      list(
        services = sum(times[in_use] * first_rows$n_services[in_use]),
        settings = fit_cut_distribution(first_rows$n_patients[in_use],
                                        times[in_use])
      )
    }) |>
    purrr::compact()
}

#' @noRd
visible_ratio <- function(settings, kept) {
  visible_patients(settings[1] + log(kept), settings[2]) /
    visible_patients(settings[1], settings[2])
}

#' @noRd
fitted_unequal_share <- function(group_fits, kept_urogynecologist,
                                 kept_general) {
  is_urogynecologist <- names(group_fits) %in% four_group_names[1:2]
  after_loss <- purrr::map2_dbl(
    group_fits, ifelse(is_urogynecologist, kept_urogynecologist, kept_general),
    function(group_fit, kept) {
      group_fit$services * visible_ratio(group_fit$settings, kept)
    }
  )
  percent_urogynecologist(after_loss, is_urogynecologist)
}

#' @noRd
find_general_kept <- function(share_with, kept_urogynecologist, target_share) {
  # what generalists keep when the predicted share equals the one seen
  gap_at <- function(kept_general) share_with(kept_general) - target_share
  if (gap_at(kept_urogynecologist) >= 0) return(kept_urogynecologist)
  smallest_kept <- 0.01
  if (gap_at(smallest_kept) < 0) return(smallest_kept)
  stats::uniroot(gap_at, c(smallest_kept, kept_urogynecologist),
                 tol = 1e-9)$root
}

#' @noRd
find_group_change <- function(settings, seen_ratio) {
  # the change in patients that gives a group's own change in listed services
  gap_at <- function(log_kept) {
    log(visible_ratio(settings, exp(log_kept))) - log(seen_ratio)
  }
  limits <- log(c(0.01, 5))
  if (!is.finite(log(seen_ratio)) || gap_at(limits[1]) > 0) return(-99)
  if (gap_at(limits[2]) < 0) return(400)
  100 * (exp(stats::uniroot(gap_at, limits, tol = 1e-9)$root) - 1)
}

#' @noRd
read_unequal_loss <- function(pct_low, pct_high) {
  dplyr::case_when(
    pct_high < 25 ~ "Medicare Advantage would explain little of the rise",
    pct_low > 75 ~ "Medicare Advantage could explain most of the rise",
    TRUE ~ "Medicare Advantage could explain part of the rise"
  )
}

#' @noRd
check_known_equal_loss <- function(rise, known_equal, verbose = TRUE) {
  found <- rise |>
    dplyr::filter(.data$difference == 0,
                  .data$approach == cut_off_approaches[1]) |>
    dplyr::select("loss", "found_pct" = "pct_of_rise")
  compared <- dplyr::left_join(known_equal, found, by = "loss",
                               relationship = "one-to-one")
  assertthat::assert_that(
    isTRUE(all.equal(round(compared$found_pct, 1), compared$pct_of_rise)),
    msg = paste0("Stop. With equal losses the check gives ",
                 paste(round(compared$found_pct, 1), collapse = "% and "),
                 "%, not the ", paste(compared$pct_of_rise,
                                      collapse = "% and "),
                 "% already in the paper.")
  )
  log_step("Equal losses give the percentages already in the paper",
           verbose = verbose)
  TRUE
}

#' @noRd
calculate_unequal_loss <- function(first_rows, last_rows, scenarios,
                                   losses_tried, first_times, last_times) {
  # every number of the check for one set of physicians
  share_before <- percent_urogynecologist(first_times * first_rows$n_services,
                                          first_rows$is_urogynecologist)
  share_after <- percent_urogynecologist(last_times * last_rows$n_services,
                                         last_rows$is_urogynecologist)
  group_fits <- fit_groups(first_rows, first_times)
  spread_kept <- function(kept_urogynecologist, kept_general) {
    ifelse(first_rows$is_urogynecologist, kept_urogynecologist, kept_general)
  }
  predicted <- purrr::map2(
    scenarios$kept, scenarios$kept_general,
    function(kept_urogynecologist, kept_general) {
      kept_each <- spread_kept(kept_urogynecologist, kept_general)
      c(thinned_share(first_rows, kept_each, first_times),
        fitted_unequal_share(group_fits, kept_urogynecologist, kept_general),
        raised_cut_off_share(first_rows, kept_each, first_times)) -
        share_before
    }
  ) |>
    unlist()
  general_kept <- purrr::map(losses_tried, function(kept_urogynecologist) {
    c(find_general_kept(function(kept_general) {
      thinned_share(first_rows, spread_kept(kept_urogynecologist,
                                            kept_general), first_times)
    }, kept_urogynecologist, share_after),
    find_general_kept(function(kept_general) {
      fitted_unequal_share(group_fits, kept_urogynecologist, kept_general)
    }, kept_urogynecologist, share_after))
  }) |>
    unlist()
  group_changes <- purrr::map_dbl(
    intersect(four_group_names, unique(first_rows$surgeon_group)),
    function(group_name) {
      group_fit <- group_fits[[group_name]]
      if (is.null(group_fit)) return(NA_real_)
      services_after <- sum((last_times * last_rows$n_services)[
        last_rows$surgeon_group == group_name
      ])
      find_group_change(group_fit$settings,
                        services_after / group_fit$services)
    }
  )
  list(observed = share_after - share_before, predicted = predicted,
       pct = 100 * predicted / (share_after - share_before),
       general_kept = general_kept, group_changes = group_changes)
}

#' @noRd
find_limits <- function(resampled, element) {
  values <- do.call(rbind, purrr::map(resampled, element))
  purrr::map(seq_len(ncol(values)), function(position) {
    stats::quantile(values[, position], c(.025, .975), names = FALSE,
                    na.rm = TRUE)
  })
}

#' How much more would generalists have to lose to Medicare Advantage?
#'
#' Medicare's files leave out patients in Medicare Advantage and any surgeon
#' under 11 patients. This check takes the surgeons listed in `first_year`,
#' lets generalists lose more patients than urogynecologists, and works out the
#' rise in the urogynecologist proportion that would follow. It also finds the
#' loss generalists would need for the whole rise. It can't show what the real
#' difference was, because no free file gives it. With no difference it gives
#' the same numbers as `check_cut_off()`.
#'
#' @param patient_rows Tibble, one row a physician, year and place of service:
#'   `Rndrng_NPI`, `puf_year`, `Place_Of_Srvc`, `specialty_group`,
#'   `n_patients` (11 or more) and `n_services`.
#' @param losses Tibble with `loss`, a name, and `kept`, the proportion of
#'   patients urogynecologists keep (above 0, up to 1).
#' @param differences Percentage points by which generalists' patients are more
#'   often in Medicare Advantage in `last_year`, for example `c(0, 13, 20)`.
#' @param plan_share Percent of urogynecologists' patients in Medicare
#'   Advantage in `last_year`.
#' @param main_difference The one of `differences` used for the reading.
#' @param first_year,last_year The two years compared.
#' @param n_resamples How many times physicians are resampled for intervals.
#' @param seed Random seed, so the intervals can be repeated.
#' @param verbose `TRUE` logs inputs, steps and tables to the console.
#'
#' @return List of four tibbles without physician counts. `rise`: for each
#'   loss, difference and approach, the predicted rise and its percentage of
#'   the observed one (95% interval). `needed_loss`: the loss generalists would
#'   need for the whole rise and the plan share it means. `group_changes`: for
#'   each group, the change in patients that would give its own change in listed
#'   services. `reading`: the sentence fixed in the plan, for each loss.
#'
#' @importFrom assertthat assert_that is.count is.number
#' @importFrom dplyr mutate filter select left_join case_when
#' @importFrom purrr map map_dbl map2 map2_dbl compact
#' @importFrom rlang .data
#' @importFrom stats uniroot quantile
#' @importFrom tibble tibble
#' @importFrom tidyr expand_grid
#'
#' @examples
#' # 60 busy urogynecologists. 60 urologists near the cut-off, 20 of whom are
#' # still listed in 2023
#' toy_rows <- tibble::tibble(
#'   Rndrng_NPI = as.character(c(1:120, 1:60, 61:80)),
#'   puf_year = rep(c(2013L, 2023L), c(120, 80)), Place_Of_Srvc = "F",
#'   specialty_group = c(rep("URPS (OB/GYN)", 60), rep("Urology", 60),
#'                       rep("URPS (OB/GYN)", 60), rep("Urology", 20)),
#'   n_patients = c(20:79, rep(11:22, 5), 20:79, rep(11:15, 4)),
#'   n_services = n_patients
#' )
#'
#' # Example 1: the study's settings, few resamples
#' check_unequal_loss(
#'   patient_rows = toy_rows,
#'   losses = tibble::tibble(loss = "15%", kept = .85),
#'   differences = c(0, 13), plan_share = 52, main_difference = 13,
#'   first_year = 2013, last_year = 2023, n_resamples = 10, seed = 1,
#'   verbose = FALSE
#' )$reading
#' #> # A tibble: 1 x 3, with loss, difference and reading
#'
#' # Example 2: the loss generalists would need for the whole rise
#' check_unequal_loss(
#'   patient_rows = toy_rows,
#'   losses = tibble::tibble(loss = "15%", kept = .85),
#'   differences = c(0, 20), plan_share = 52, main_difference = 20,
#'   first_year = 2013, last_year = 2023, n_resamples = 10, seed = 1,
#'   verbose = FALSE
#' )$needed_loss
#' #> one row for each approach, first with no loss for urogynecologists
#'
#' # Example 3: two losses, with the log in the console
#' check_unequal_loss(
#'   patient_rows = toy_rows,
#'   losses = tibble::tibble(loss = c("5%", "20%"), kept = c(.95, .8)),
#'   differences = c(0, 13, 20), plan_share = 52, main_difference = 13,
#'   first_year = 2013, last_year = 2023, n_resamples = 10, seed = 57288,
#'   verbose = TRUE
#' )$group_changes
#' @export
check_unequal_loss <- function(patient_rows, losses, differences = c(0, 13, 20),
                               plan_share = 52, main_difference = 13,
                               first_year = 2013, last_year = 2023,
                               n_resamples = 1000, seed = 57288,
                               verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    is.data.frame(patient_rows), is.data.frame(losses),
    is.numeric(differences), all(differences >= 0),
    assertthat::is.number(plan_share), plan_share > 0, plan_share < 100,
    assertthat::is.number(first_year), assertthat::is.number(last_year),
    first_year < last_year, assertthat::is.count(n_resamples),
    assertthat::is.number(seed)
  )
  assertthat::assert_that(
    main_difference %in% differences,
    msg = "The main difference must be one of the differences"
  )
  check_table(patient_rows, c("Rndrng_NPI", "puf_year", "Place_Of_Srvc",
                              "specialty_group", "n_patients", "n_services"),
              c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"), "Patient rows")
  check_table(losses, c("loss", "kept"), "loss", "Losses")
  assertthat::assert_that(
    all(losses$kept > 0 & losses$kept <= 1),
    all(patient_rows$n_patients >= smallest_listed),
    msg = "kept must be above 0 and up to 1, and patients 11 or more"
  )
  log_step("Inputs: ", nrow(patient_rows), " rows, ", first_year, " and ",
           last_year, ", ", nrow(losses), " losses, differences of ",
           paste(differences, collapse = ", "), " points from ", plan_share,
           "%, ", n_resamples, " resamples, seed ", seed, verbose = verbose)

  both_years <- patient_rows |>
    add_surgeon_group() |>
    dplyr::filter(.data$puf_year %in% c(first_year, last_year))
  in_first <- both_years$puf_year == first_year
  first_rows <- both_years[in_first, ]
  last_rows <- both_years[!in_first, ]
  assertthat::assert_that(nrow(first_rows) > 0, nrow(last_rows) > 0,
                          msg = "Both years need rows")
  scenarios <- tidyr::expand_grid(losses, difference = differences) |>
    dplyr::mutate(kept_general = kept_with_difference(.data$kept, plan_share,
                                                      .data$difference))
  losses_tried <- c(None = 1, stats::setNames(losses$kept, losses$loss))
  calculate_with <- function(times) {
    calculate_unequal_loss(first_rows, last_rows, scenarios, losses_tried,
                           times[in_first], times[!in_first])
  }
  as_seen <- calculate_with(rep(1, nrow(both_years)))
  resampled <- resample_people(both_years$Rndrng_NPI, n_resamples, seed) |>
    purrr::map(calculate_with)
  log_step("Finished ", n_resamples, " resamples", verbose = verbose)

  rise_limits <- find_limits(resampled, "pct")
  rise <- scenarios |>
    dplyr::mutate(
      urogynecologist_loss_pct = 100 * (1 - .data$kept),
      generalist_loss_pct = 100 * (1 - .data$kept_general)
    ) |>
    dplyr::select(-"kept", -"kept_general") |>
    tidyr::expand_grid(approach = cut_off_approaches) |>
    dplyr::mutate(
      observed_rise = as_seen$observed, predicted_rise = as_seen$predicted,
      pct_of_rise = as_seen$pct, pct_low = purrr::map_dbl(rise_limits, 1),
      pct_high = purrr::map_dbl(rise_limits, 2)
    )
  kept_limits <- find_limits(resampled, "general_kept")
  share_or_blank <- function(kept_general, loss, kept_urogynecologist) {
    ifelse(loss == "None", NA_real_,
           implied_plan_share(kept_urogynecologist, kept_general, plan_share))
  }
  needed_loss <- tidyr::expand_grid(
    tibble::tibble(loss = names(losses_tried), kept = unname(losses_tried)),
    approach = unequal_approaches
  ) |>
    dplyr::mutate(
      kept_general = as_seen$general_kept,
      kept_low = purrr::map_dbl(kept_limits, 2),
      kept_high = purrr::map_dbl(kept_limits, 1),
      urogynecologist_loss_pct = 100 * (1 - .data$kept),
      needed_loss_pct = 100 * (1 - .data$kept_general),
      needed_low = 100 * (1 - .data$kept_low),
      needed_high = 100 * (1 - .data$kept_high),
      plan_share_needed = share_or_blank(.data$kept_general, .data$loss,
                                         .data$kept),
      plan_share_low = share_or_blank(.data$kept_low, .data$loss, .data$kept),
      plan_share_high = share_or_blank(.data$kept_high, .data$loss, .data$kept)
    ) |>
    dplyr::select(-dplyr::starts_with("kept"))
  change_limits <- find_limits(resampled, "group_changes")
  group_changes <- tibble::tibble(
    surgeon_group = intersect(four_group_names,
                              unique(first_rows$surgeon_group)),
    implied_change_pct = as_seen$group_changes,
    change_low = purrr::map_dbl(change_limits, 1),
    change_high = purrr::map_dbl(change_limits, 2)
  )
  reading <- rise |>
    dplyr::filter(.data$difference == main_difference,
                  .data$approach == cut_off_approaches[1]) |>
    dplyr::mutate(reading = read_unequal_loss(.data$pct_low,
                                              .data$pct_high)) |>
    dplyr::select("loss", "difference", "reading")
  log_table(rise, "Rise that lost patients alone would give", verbose)
  log_table(needed_loss, "Loss generalists would need for the whole rise",
            verbose)
  log_table(group_changes, "Change in patients that fits each group", verbose)
  log_table(reading, "Reading", verbose)
  list(rise = rise, needed_loss = needed_loss, group_changes = group_changes,
       reading = reading)
}

#' @noRd
run_unequal_loss <- function(input_paths, step = c("trial", "full"),
                             ascertainment_path =
                               "tables/table_s1_ascertainment_by_year.csv",
                             known_totals = c(1507, 139296), known_rise = 16.4,
                             known_equal_pct = c(37.6, 16.8),
                             n_resamples = 1000, seed = 57288, verbose = TRUE) {
  step <- match.arg(step)
  log_step("Inputs: step ", step, ", cache ", input_paths$cache,
           ", study code ", input_paths$repo, verbose = verbose)
  patient_rows <- load_patient_rows(input_paths, known_totals, verbose)
  if (step == "trial") {
    set.seed(seed)
    few_people <- sample(unique(patient_rows$Rndrng_NPI),
                         min(200, dplyr::n_distinct(patient_rows$Rndrng_NPI)))
    patient_rows <- dplyr::filter(patient_rows,
                                  .data$Rndrng_NPI %in% few_people)
    n_resamples <- min(50, n_resamples)
  }
  losses <- read_national_losses(ascertainment_path, 2013, 2023, verbose)
  check_tables <- check_unequal_loss(patient_rows, losses, c(0, 13, 20), 52, 13,
                                     2013, 2023, n_resamples, seed, verbose)
  if (step == "full") {
    assertthat::assert_that(
      round(check_tables$rise$observed_rise[1], 1) == known_rise,
      msg = "Stop. The rise is not the one already reported."
    )
    check_known_equal_loss(
      check_tables$rise,
      tibble::tibble(loss = losses$loss, pct_of_rise = known_equal_pct),
      verbose
    )
  }
  tables_folder <- file.path(input_paths$tables_folder, "unequal_loss",
                             if (step == "trial") "trial" else "")
  purrr::iwalk(check_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the ", step, " step", verbose = verbose)
  invisible(check_tables)
}
