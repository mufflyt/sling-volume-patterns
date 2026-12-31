#' Compare the study cohort with all national Medicare claims for the code
#'
#' Divides the cohort's observed services by the national total in the CMS
#' Geography and Service file, which is not limited by the per-clinician
#' threshold of 11 beneficiaries. National services also count assistants at
#' surgery and facility lines from ambulatory surgery centers, so the share is
#' a conservative floor. Services are never divided by beneficiaries, because
#' one patient can have several services.
#'
#' @param annual_volume Tibble, one row per `year` and `specialty`, with
#'   `n_services` and `n_surgeons`.
#' @param national_volume Tibble, one row per `year` and `place_of_service`
#'   ("F" facility, "O" office), with `n_rendering_providers`,
#'   `n_beneficiaries` and `n_services`.
#' @param enrollment Tibble with `year` and `female_ffs_partB`.
#' @param verbose Logical. Log inputs, steps and the returned table?
#'
#' @return Tibble with one row per year present in all three inputs.
#'
#' @importFrom dplyr inner_join summarise mutate select arrange
#' @importFrom assertthat assert_that
#' @importFrom rlang .data
#'
#' @examples
#' cohort <- tibble::tibble(
#'   year = c(2013L, 2023L), specialty = "Urology",
#'   n_services = c(400, 300), n_surgeons = c(20, 15)
#' )
#' national <- tibble::tibble(
#'   year = c(2013L, 2023L), place_of_service = "F",
#'   n_rendering_providers = c(90, 60), n_beneficiaries = c(800, 600),
#'   n_services = c(1000, 750)
#' )
#' women <- tibble::tibble(
#'   year = c(2013L, 2023L), female_ffs_partB = c(1e6, 9e5)
#' )
#'
#' # 1. Steady capture: 40% of services in both years
#' calculate_ascertainment(
#'   annual_volume = cohort, national_volume = national,
#'   enrollment = women, verbose = FALSE
#' )$pct_national_services
#' #> [1] 40 40
#'
#' # 2. Same call, reading the cohort's rate per 100,000 women
#' calculate_ascertainment(
#'   annual_volume = cohort, national_volume = national,
#'   enrollment = women, verbose = FALSE
#' )$cohort_rate_per_100k
#' #> [1] 40.0 33.3
#'
#' # 3. One year only, with the log on
#' calculate_ascertainment(
#'   annual_volume = cohort[1, ], national_volume = national[1, ],
#'   enrollment = women[1, ], verbose = TRUE
#' )$national_rate_per_100k
#' #> [1] 100
#' @export
calculate_ascertainment <- function(annual_volume, national_volume,
                                    enrollment, verbose = TRUE) {
  check_verbose(verbose)
  check_table(annual_volume, c("year", "specialty", "n_services"),
              c("year", "specialty"), "annual_volume")
  national_columns <- c("n_rendering_providers", "n_beneficiaries",
                        "n_services")
  check_table(national_volume, c("year", "place_of_service", national_columns),
              c("year", "place_of_service"), "national_volume")
  check_table(enrollment, c("year", "female_ffs_partB"), "year", "enrollment")
  log_step("Ascertainment inputs: ", nrow(annual_volume), " cohort rows, ",
           nrow(national_volume), " national rows, ", nrow(enrollment),
           " enrollment rows", verbose = verbose)

  cohort_by_year <- annual_volume |>
    dplyr::summarise(cohort_services = sum(.data$n_services), .by = "year")
  national_by_year <- national_volume |>
    dplyr::summarise(
      national_facility_billers = sum(
        .data$n_rendering_providers[.data$place_of_service == "F"]
      ),
      national_beneficiaries = sum(.data$n_beneficiaries),
      national_services = sum(.data$n_services), .by = "year"
    )
  ascertainment <- cohort_by_year |>
    dplyr::inner_join(national_by_year, by = "year",
                      relationship = "one-to-one") |>
    dplyr::inner_join(
      dplyr::select(enrollment, "year", "female_ffs_partB"),
      by = "year", relationship = "one-to-one"
    ) |>
    dplyr::arrange(.data$year) |>
    dplyr::mutate(
      pct_national_services =
        100 * .data$cohort_services / .data$national_services,
      cohort_rate_per_100k =
        1e5 * .data$cohort_services / .data$female_ffs_partB,
      national_rate_per_100k =
        1e5 * .data$national_services / .data$female_ffs_partB,
      services_per_national_biller =
        .data$national_services / .data$national_facility_billers
    )
  log_step("Joined ", nrow(ascertainment), " years", verbose = verbose)
  assertthat::assert_that(
    all(ascertainment$pct_national_services <= 100),
    msg = "Cohort services exceed the national total in at least one year."
  )
  log_table(ascertainment, "Ascertainment by year", verbose)
}

#' Bound the URPS share when some national volume has no visible surgeon
#'
#' The lower bound treats every unobserved unit as non-URPS and the upper
#' bound treats every unobserved unit as URPS. These are logical limits, not
#' confidence intervals.
#'
#' @param annual_volume Tibble as in [calculate_ascertainment()].
#' @param national_volume Tibble as in [calculate_ascertainment()].
#' @param national_total Name of the national column used as the total. Only
#'   "n_services" is accepted, because the cohort is counted in services.
#' @param verbose Logical. Log inputs, steps and the returned table?
#'
#' @return Tibble, one row per year: observed share and the two bounds, in %.
#'
#' @importFrom dplyr inner_join summarise transmute
#' @importFrom assertthat assert_that
#' @importFrom rlang .data
#'
#' @examples
#' cohort <- tibble::tibble(
#'   year = 2023L, specialty = c("URPS (OB/GYN)", "Urology"),
#'   n_services = c(75, 25), n_surgeons = c(4, 2)
#' )
#' national <- tibble::tibble(
#'   year = 2023L, place_of_service = "F", n_rendering_providers = 40,
#'   n_beneficiaries = 200, n_services = 250
#' )
#'
#' # 1. 150 of 250 services unseen: 75% observed, 30% to 90% possible
#' bound_urps_share(
#'   annual_volume = cohort, national_volume = national,
#'   national_total = "n_services", verbose = FALSE
#' )
#' #>    year urps_share_observed urps_share_lower urps_share_upper
#' #> 1  2023                  75               30               90
#'
#' # 2. Fewer unseen services give narrower bounds: 60% to 80%
#' bound_urps_share(
#'   annual_volume = cohort,
#'   national_volume = dplyr::mutate(national, n_services = 125),
#'   national_total = "n_services", verbose = FALSE
#' )$urps_share_lower
#' #> [1] 60
#'
#' # 3. Everything observed: the bounds meet at 75%
#' bound_urps_share(
#'   annual_volume = cohort,
#'   national_volume = dplyr::mutate(national, n_services = 100),
#'   national_total = "n_services", verbose = TRUE
#' )$urps_share_upper
#' #> [1] 75
#' @export
bound_urps_share <- function(annual_volume, national_volume,
                             national_total = "n_services",
                             verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    identical(national_total, "n_services"),
    msg = "The bounds compare services with services, not with patients."
  )
  check_table(annual_volume, c("year", "specialty", "n_services"),
              c("year", "specialty"), "annual_volume")
  check_table(national_volume, c("year", "place_of_service", national_total),
              c("year", "place_of_service"), "national_volume")
  log_step("Bounding the URPS share with ", national_total, verbose = verbose)
  share_bounds <- annual_volume |>
    dplyr::summarise(
      urps_services = sum(
        .data$n_services[.data$specialty %in% urps_specialties]
      ),
      cohort_services = sum(.data$n_services), .by = "year"
    ) |>
    dplyr::inner_join(
      dplyr::summarise(national_volume,
                       national_units = sum(.data[[national_total]]),
                       .by = "year"),
      by = "year", relationship = "one-to-one"
    )
  assertthat::assert_that(
    all(share_bounds$national_units >= share_bounds$cohort_services),
    msg = "The national total is smaller than the cohort."
  )
  share_bounds <- share_bounds |>
    dplyr::transmute(
      year = .data$year,
      urps_share_observed = 100 * .data$urps_services / .data$cohort_services,
      urps_share_lower = 100 * .data$urps_services / .data$national_units,
      urps_share_upper = 100 * (
        .data$urps_services + .data$national_units - .data$cohort_services
      ) / .data$national_units
    )
  log_table(share_bounds, "URPS share bounds", verbose)
}
