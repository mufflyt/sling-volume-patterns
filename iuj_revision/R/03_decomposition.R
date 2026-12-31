#' @noRd
shapley_two <- function(first_start, first_end, second_start, second_end) {
  # exact split of a change in first * second
  list(
    first = (first_end - first_start) * (second_start + second_end) / 2,
    second = (second_end - second_start) * (first_start + first_end) / 2
  )
}

#' Split a change in service volume into surgeons, volume and mix
#'
#' Within a specialty, services equal surgeons times mean services per surgeon,
#' and the change is divided exactly between the two (Shapley weights, the
#' average over both orders of change). For the whole cohort the change is
#' divided three ways: the total number of surgeons, the specialty mix of
#' those surgeons, and the services per surgeon within specialty.
#'
#' @param annual_volume Tibble, one row per `year` and `specialty`, with
#'   `n_services` and `n_surgeons` (all above zero in the two years).
#' @param start_year,end_year Years to compare.
#' @param verbose Logical. Log inputs, steps and returned tables?
#'
#' @return List of two tibbles: `by_specialty` and `overall`.
#'
#' @importFrom dplyr filter full_join mutate transmute summarise
#' @importFrom purrr map_dbl
#' @importFrom assertthat assert_that
#' @importFrom rlang .data
#'
#' @examples
#' toy <- tibble::tribble(
#'   ~year, ~specialty, ~n_services, ~n_surgeons,
#'   2013L, "URPS (OB/GYN)", 100, 10,
#'   2013L, "Urology",       100, 10,
#'   2023L, "URPS (OB/GYN)", 120, 10,
#'   2023L, "Urology",        40,  4
#' )
#'
#' # 1. Urology lost 60 services, all from having 6 fewer surgeons
#' decompose_service_decline(
#'   annual_volume = toy, start_year = 2013, end_year = 2023, verbose = FALSE
#' )$by_specialty$due_to_surgeon_count
#' #> [1]   0 -60
#'
#' # 2. URPS gained 20 services from busier surgeons
#' decompose_service_decline(
#'   annual_volume = toy, start_year = 2013, end_year = 2023, verbose = FALSE
#' )$by_specialty$due_to_volume_per_surgeon
#' #> [1] 20  0
#'
#' # 3. Reversed in time, the cohort change is +40 rather than -40
#' sum(decompose_service_decline(
#'   annual_volume = toy, start_year = 2023, end_year = 2013, verbose = TRUE
#' )$overall$services_change)
#' #> [1] 40
#' @export
decompose_service_decline <- function(annual_volume, start_year = 2013,
                                      end_year = 2023, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    assertthat::is.number(start_year), assertthat::is.number(end_year),
    start_year != end_year
  )
  check_table(annual_volume, c("year", "specialty", "n_services", "n_surgeons"),
              c("year", "specialty"), "annual_volume")
  absent_years <- setdiff(c(start_year, end_year), annual_volume$year)
  assertthat::assert_that(
    length(absent_years) == 0,
    msg = paste("annual_volume has no rows for", toString(absent_years))
  )
  log_step("Decomposing ", start_year, " to ", end_year, verbose = verbose)

  year_columns <- c("specialty", "n_services", "n_surgeons")
  paired_years <- dplyr::full_join(
    dplyr::filter(annual_volume, .data$year == start_year) |>
      dplyr::select(dplyr::all_of(year_columns)),
    dplyr::filter(annual_volume, .data$year == end_year) |>
      dplyr::select(dplyr::all_of(year_columns)),
    by = "specialty", suffix = c("_start", "_end"),
    relationship = "one-to-one"
  )
  assertthat::assert_that(
    !anyNA(paired_years), all(paired_years$n_surgeons_start > 0),
    all(paired_years$n_surgeons_end > 0),
    msg = "Each specialty needs surgeons in both years."
  )
  paired_years <- paired_years |>
    dplyr::mutate(
      volume_start = .data$n_services_start / .data$n_surgeons_start,
      volume_end = .data$n_services_end / .data$n_surgeons_end
    )
  total_change <- sum(paired_years$n_services_end) -
    sum(paired_years$n_services_start)

  specialty_parts <- shapley_two(
    paired_years$n_surgeons_start, paired_years$n_surgeons_end,
    paired_years$volume_start, paired_years$volume_end
  )
  by_specialty <- paired_years |>
    dplyr::mutate(
      change_services = .data$n_services_end - .data$n_services_start,
      pct_of_total_change = 100 * .data$change_services / total_change,
      due_to_surgeon_count = specialty_parts$first,
      due_to_volume_per_surgeon = specialty_parts$second
    )

  overall <- decompose_cohort_change(paired_years) |>
    dplyr::mutate(
      pct_of_total_change = 100 * .data$services_change / total_change
    )
  assertthat::assert_that(
    abs(sum(overall$services_change) - total_change) < 1e-6,
    abs(sum(by_specialty$due_to_surgeon_count +
              by_specialty$due_to_volume_per_surgeon) - total_change) < 1e-6
  )
  log_table(by_specialty, "Decomposition by specialty", verbose)
  log_table(overall, "Cohort decomposition", verbose)
  list(by_specialty = by_specialty, overall = overall)
}

#' @noRd
decompose_cohort_change <- function(paired_years) {
  surgeons <- list(sum(paired_years$n_surgeons_start),
                   sum(paired_years$n_surgeons_end))
  mix <- list(paired_years$n_surgeons_start / surgeons[[1]],
              paired_years$n_surgeons_end / surgeons[[2]])
  volume <- list(paired_years$volume_start, paired_years$volume_end)
  services_at <- function(s, m, v) {
    surgeons[[s]] * sum(mix[[m]] * volume[[v]])
  }
  # Shapley values for three factors: weights 1/3, 1/6, 1/6, 1/3
  tibble::tibble(
    component = c("Total number of observable surgeons",
                  "Specialty mix of surgeons",
                  "Services per surgeon within specialty"),
    services_change = c(
      (services_at(2, 1, 1) - services_at(1, 1, 1)) / 3 +
        (services_at(2, 2, 1) - services_at(1, 2, 1)) / 6 +
        (services_at(2, 1, 2) - services_at(1, 1, 2)) / 6 +
        (services_at(2, 2, 2) - services_at(1, 2, 2)) / 3,
      (services_at(1, 2, 1) - services_at(1, 1, 1)) / 3 +
        (services_at(2, 2, 1) - services_at(2, 1, 1)) / 6 +
        (services_at(1, 2, 2) - services_at(1, 1, 2)) / 6 +
        (services_at(2, 2, 2) - services_at(2, 1, 2)) / 3,
      (services_at(1, 1, 2) - services_at(1, 1, 1)) / 3 +
        (services_at(2, 1, 2) - services_at(2, 1, 1)) / 6 +
        (services_at(1, 2, 2) - services_at(1, 2, 1)) / 6 +
        (services_at(2, 2, 2) - services_at(2, 2, 1)) / 3
    )
  )
}
