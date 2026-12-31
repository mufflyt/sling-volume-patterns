# Was the rise in the urogynecologist proportion steady? Checks added after
# the main analysis, from yearly totals only.

#' @noRd
count_urogynecologist_services <- function(annual_volume) {
  annual_volume |>
    dplyr::summarise(
      n_urogynecologist = sum(.data$`Total slings`[
        stringr::str_detect(.data$Specialty, "URPS")
      ]),
      n_services = sum(.data$`Total slings`), .by = "Year"
    ) |>
    dplyr::rename(year = "Year")
}

#' @noRd
estimate_share_slope <- function(annual_shares, check_name, lag_years = 0) {
  share_model <- stats::lm(share ~ year, annual_shares)
  slope_variance <- if (lag_years > 0) {
    sandwich::NeweyWest(share_model, lag = lag_years, prewhite = FALSE,
                        adjust = TRUE)
  } else {
    stats::vcov(share_model)
  }
  slope <- unname(stats::coef(share_model)["year"])
  margin <- stats::qt(.975, stats::df.residual(share_model)) *
    sqrt(slope_variance["year", "year"])
  tibble::tibble(check = check_name, slope = slope, low = slope - margin,
                 high = slope + margin, n_years = nrow(annual_shares))
}

#' Check whether the urogynecologist proportion rose steadily
#'
#' Refits the yearly change in the proportion of observed services performed by
#' urogynecologists in four ways: as in the main analysis; allowing for
#' correlation between neighboring years (Newey-West); without the disrupted
#' years; and separately before and from `split_year`. It also tests whether
#' the change was curved. These checks were added after the main analysis.
#'
#' @param annual_shares Tibble with `year`, `n_urogynecologist` and
#'   `n_services`, one row a year with no gaps.
#' @param disrupted_years Years to leave out in one check.
#' @param split_year First year of the later period.
#' @param verbose `TRUE` logs the inputs and the table to the console.
#'
#' @return Tibble: `check`, `slope`, `low` and `high` in percentage points a
#'   year with a 95% interval, `n_years`, and `p_curved` on the first row.
#'
#' @importFrom assertthat assert_that is.number
#' @importFrom dplyr mutate filter bind_rows
#' @importFrom sandwich NeweyWest
#' @importFrom stats lm coef vcov qt df.residual
#'
#' @examples
#' # Example 1: a steady rise of 2 points a year
#' steady <- tibble::tibble(
#'   year = 2013:2023, n_services = 1000,
#'   n_urogynecologist = 500 + 20 * (0:10) + rep(c(1, -1), 6)[1:11]
#' )
#' check_share_trend(steady, disrupted_years = 2020:2021,
#'                   split_year = 2020, verbose = FALSE)$slope[1]
#' #> [1] 2
#'
#' # Example 2: a rise that stops in 2018 is curved
#' stopped <- dplyr::mutate(steady, n_urogynecologist =
#'   500 + 20 * pmin(0:10, 5) + rep(c(1, -1), 6)[1:11])
#' check_share_trend(stopped, disrupted_years = 2020:2021,
#'                   split_year = 2020, verbose = FALSE)$p_curved[1] < .001
#' #> [1] TRUE
#'
#' # Example 3: another split, with the log in the console
#' check_share_trend(stopped, disrupted_years = 2020, split_year = 2018,
#'                   verbose = TRUE)
#' @export
check_share_trend <- function(annual_shares, disrupted_years = 2020:2021,
                              split_year = 2020, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(is.data.frame(annual_shares),
                          is.numeric(disrupted_years),
                          assertthat::is.number(split_year))
  check_table(annual_shares, c("year", "n_urogynecologist", "n_services"),
              "year", "Yearly shares")
  assertthat::assert_that(
    all(diff(sort(annual_shares$year)) == 1), msg = "There is a missing year"
  )
  log_step("Inputs: ", nrow(annual_shares), " years, left out in one check: ",
           paste(disrupted_years, collapse = ", "), "; split at ", split_year,
           verbose = verbose)
  annual_shares <- dplyr::arrange(annual_shares, .data$year) |>
    dplyr::mutate(share = 100 * .data$n_urogynecologist / .data$n_services,
                  year_squared = (.data$year - mean(.data$year))^2)
  curved_model <- stats::lm(share ~ year + year_squared, annual_shares)
  first_year <- min(annual_shares$year)
  last_year <- max(annual_shares$year)
  trend_checks <- dplyr::bind_rows(
    estimate_share_slope(annual_shares, "Main analysis"),
    estimate_share_slope(annual_shares, "Years may be correlated", 1),
    estimate_share_slope(
      dplyr::filter(annual_shares, !.data$year %in% disrupted_years),
      "Without disrupted years"
    ),
    estimate_share_slope(
      dplyr::filter(annual_shares, .data$year < split_year),
      paste(first_year, "to", split_year - 1)
    ),
    estimate_share_slope(
      dplyr::filter(annual_shares, .data$year >= split_year),
      paste(split_year, "to", last_year)
    )
  ) |>
    dplyr::mutate(p_curved = c(
      summary(curved_model)$coefficients["year_squared", 4], rep(NA_real_, 4)
    ))
  log_table(trend_checks, "Checks of the yearly change", verbose)
  trend_checks
}
