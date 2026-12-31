#' @noRd
coefficient_interval <- function(fitted_model, term, conf_level) {
  # one t reference distribution for the interval and the P value
  estimates <- stats::coef(summary(fitted_model))
  residual_df <- stats::df.residual(fitted_model)
  critical_t <- stats::qt(1 - (1 - conf_level) / 2, residual_df)
  estimate <- estimates[term, 1]
  standard_error <- estimates[term, 2]
  tibble::tibble(
    estimate = estimate,
    low = estimate - critical_t * standard_error,
    high = estimate + critical_t * standard_error,
    p = 2 * stats::pt(-abs(estimate / standard_error), residual_df),
    residual_df = residual_df
  )
}

#' Fit the enrollment-adjusted rate trend with a matching interval and P value
#'
#' Quasi-Poisson model of annual services with log enrollment as an offset, a
#' linear year term centered at 2018 and an indicator for one disrupted year.
#' The interval and the P value both use the t distribution on the residual
#' degrees of freedom, so they cannot disagree.
#'
#' @param annual_counts Tibble with `year`, `n_services` and
#'   `female_ffs_beneficiaries`, one row per year.
#' @param disruption_year Year given its own indicator (2020).
#' @param conf_level Confidence level between 0 and 1.
#' @param verbose Logical. Log inputs, steps and the returned table?
#'
#' @return One-row tibble: yearly rate ratio with interval and P value, the
#'   modeled ten-year change and the endpoint-to-endpoint change, in %.
#'
#' @importFrom stats glm quasipoisson
#' @importFrom assertthat assert_that
#' @importFrom rlang .data
#'
#' @examples
#' flat <- tibble::tibble(
#'   year = 2013:2023, female_ffs_beneficiaries = 1e6,
#'   n_services = c(101, 99, 100, 102, 98, 100, 101, 60, 99, 100, 101)
#' )
#'
#' # 1. No trend apart from the 2020 dip
#' round(fit_rate_trend(
#'   annual_counts = flat, disruption_year = 2020, conf_level = 0.95,
#'   verbose = FALSE
#' )$rate_ratio, 2)
#' #> [1] 1
#'
#' # 2. A steady 5% fall a year
#' falling <- dplyr::mutate(
#'   flat, n_services = 1000 * 0.95^(year - 2013) + c(1, -1, 0, 1, -1, 0,
#'                                                    1, -1, 0, 1, -1)
#' )
#' round(fit_rate_trend(
#'   annual_counts = falling, disruption_year = 2020, conf_level = 0.95,
#'   verbose = FALSE
#' )$rate_ratio, 2)
#' #> [1] 0.95
#'
#' # 3. A 90% interval with the log on; it is narrower than the 95% one
#' fit_rate_trend(
#'   annual_counts = falling, disruption_year = 2020, conf_level = 0.90,
#'   verbose = TRUE
#' )$conf_high < 1
#' #> [1] TRUE
#' @export
fit_rate_trend <- function(annual_counts, disruption_year = 2020,
                           conf_level = 0.95, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(conf_level > 0, conf_level < 1)
  check_table(annual_counts,
              c("year", "n_services", "female_ffs_beneficiaries"),
              "year", "annual_counts")
  model_rows <- annual_counts |>
    dplyr::arrange(.data$year) |>
    dplyr::mutate(
      year_centered = .data$year - 2018,
      is_disrupted = as.integer(.data$year == disruption_year)
    )
  log_step("Rate model on ", nrow(model_rows), " years", verbose = verbose)
  rate_model <- stats::glm(
    n_services ~ year_centered + is_disrupted,
    family = stats::quasipoisson(),
    offset = log(female_ffs_beneficiaries), data = model_rows
  )
  year_term <- coefficient_interval(rate_model, "year_centered", conf_level)
  annual_rate <- model_rows$n_services / model_rows$female_ffs_beneficiaries
  rate_trend <- tibble::tibble(
    rate_ratio = exp(year_term$estimate),
    conf_low = exp(year_term$low),
    conf_high = exp(year_term$high),
    p_value = year_term$p,
    residual_df = year_term$residual_df,
    modeled_decade_change_pct = 100 * (exp(10 * year_term$estimate) - 1),
    modeled_decade_low = 100 * (exp(10 * year_term$low) - 1),
    modeled_decade_high = 100 * (exp(10 * year_term$high) - 1),
    endpoint_change_pct =
      100 * (dplyr::last(annual_rate) / dplyr::first(annual_rate) - 1)
  )
  log_table(rate_trend, "Rate trend", verbose)
}

#' @noRd
fit_one_share <- function(share_group, member_specialties, annual_volume,
                          conf_level) {
  share_rows <- annual_volume |>
    dplyr::summarise(
      group_services =
        sum(.data$n_services[.data$specialty %in% member_specialties]),
      other_services =
        sum(.data$n_services[!.data$specialty %in% member_specialties]),
      .by = "year"
    ) |>
    dplyr::arrange(.data$year) |>
    dplyr::mutate(
      year_centered = .data$year - 2018,
      share_pct = 100 * .data$group_services /
        (.data$group_services + .data$other_services)
    )
  linear_term <- coefficient_interval(
    stats::lm(share_pct ~ year_centered, data = share_rows),
    "year_centered", conf_level
  )
  logit_term <- coefficient_interval(
    stats::glm(cbind(group_services, other_services) ~ year_centered,
               family = stats::quasibinomial(), data = share_rows),
    "year_centered", conf_level
  )
  tibble::tibble(
    share_group = share_group,
    first_share_pct = dplyr::first(share_rows$share_pct),
    last_share_pct = dplyr::last(share_rows$share_pct),
    ols_slope_pp = linear_term$estimate, ols_low = linear_term$low,
    ols_high = linear_term$high, ols_p = linear_term$p,
    odds_ratio = exp(logit_term$estimate),
    odds_ratio_low = exp(logit_term$low),
    odds_ratio_high = exp(logit_term$high), odds_ratio_p = logit_term$p
  )
}

#' Fit share trends two ways for every specialty group
#'
#' Reports the linear change in percentage points a year (ordinary least
#' squares) beside the yearly odds ratio from a quasibinomial model.
#'
#' @param annual_volume Tibble, one row per `year` and `specialty`, with
#'   `n_services`.
#' @param conf_level Confidence level between 0 and 1.
#' @param verbose Logical. Log inputs, steps and the returned table?
#'
#' @return Tibble, one row per group, "URPS, all pathways" first.
#'
#' @importFrom purrr imap
#' @importFrom dplyr bind_rows
#' @importFrom stats lm glm quasibinomial
#' @importFrom assertthat assert_that
#'
#' @examples
#' toy <- tidyr::expand_grid(
#'   year = 2013:2023, specialty = c("URPS (OB/GYN)", "Urology")
#' ) |>
#'   dplyr::mutate(n_services = ifelse(
#'     specialty == "Urology", 500, 500 + 20 * (year - 2013) + year %% 3
#'   ))
#'
#' # 1. The URPS share rises
#' fit_share_trends(
#'   annual_volume = toy, conf_level = 0.95, verbose = FALSE
#' )$ols_slope_pp[1] > 0
#' #> [1] TRUE
#'
#' # 2. The odds ratio points the same way
#' fit_share_trends(
#'   annual_volume = toy, conf_level = 0.95, verbose = FALSE
#' )$odds_ratio[1] > 1
#' #> [1] TRUE
#'
#' # 3. 99% intervals, with the log on
#' fit_share_trends(
#'   annual_volume = toy, conf_level = 0.99, verbose = TRUE
#' )$share_group
#' #> [1] "URPS, all pathways" "URPS (OB/GYN)"      "Urology"
#' @export
fit_share_trends <- function(annual_volume, conf_level = 0.95,
                             verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(conf_level > 0, conf_level < 1)
  check_table(annual_volume, c("year", "specialty", "n_services"),
              c("year", "specialty"), "annual_volume")
  share_groups <- c(
    list("URPS, all pathways" = urps_specialties),
    purrr::set_names(as.list(unique(annual_volume$specialty)))
  )
  log_step("Fitting shares for ", length(share_groups), " groups",
           verbose = verbose)
  share_trends <- purrr::imap(
    share_groups,
    function(members, group_name) {
      fit_one_share(group_name, members, annual_volume, conf_level)
    }
  ) |>
    dplyr::bind_rows()
  log_table(share_trends, "Share trends", verbose)
}

#' Fit a linear trend with an interval for an annual concentration measure
#'
#' @param annual_concentration Tibble with `year` and the measure column.
#' @param measure Name of the measure column, for example "gini" or "hhi".
#' @param conf_level Confidence level between 0 and 1.
#' @param verbose Logical. Log inputs, steps and the returned table?
#'
#' @return One-row tibble: yearly slope, interval, P value and the same
#'   change over ten years.
#'
#' @importFrom stats lm
#' @importFrom assertthat assert_that
#'
#' @examples
#' toy <- tibble::tibble(
#'   year = 2013:2023, gini = 0.27 + rep_len(c(0.01, -0.01), 11),
#'   hhi = 18 + (year - 2013) + rep_len(c(0.2, -0.2), 11)
#' )
#'
#' # 1. No Gini trend: the interval spans zero
#' fit_concentration_trend(
#'   annual_concentration = toy, measure = "gini", conf_level = 0.95,
#'   verbose = FALSE
#' )$conf_low < 0
#' #> [1] TRUE
#'
#' # 2. The HHI rises by about 1 a year
#' round(fit_concentration_trend(
#'   annual_concentration = toy, measure = "hhi", conf_level = 0.95,
#'   verbose = FALSE
#' )$slope_per_year)
#' #> [1] 1
#'
#' # 3. A 90% interval with the log on
#' fit_concentration_trend(
#'   annual_concentration = toy, measure = "hhi", conf_level = 0.90,
#'   verbose = TRUE
#' )$conf_low > 0
#' #> [1] TRUE
#' @export
fit_concentration_trend <- function(annual_concentration, measure = "gini",
                                    conf_level = 0.95, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(conf_level > 0, conf_level < 1)
  check_table(annual_concentration, c("year", measure), "year",
              "annual_concentration")
  log_step("Trend in ", measure, verbose = verbose)
  trend_model <- stats::lm(
    stats::reformulate("year", response = measure),
    data = annual_concentration
  )
  year_term <- coefficient_interval(trend_model, "year", conf_level)
  measure_trend <- tibble::tibble(
    measure = measure, slope_per_year = year_term$estimate,
    conf_low = year_term$low, conf_high = year_term$high,
    p_value = year_term$p, decade_change = 10 * year_term$estimate,
    decade_low = 10 * year_term$low, decade_high = 10 * year_term$high
  )
  log_table(measure_trend, paste("Trend in", measure), verbose)
}
