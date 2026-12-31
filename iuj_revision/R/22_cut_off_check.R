# Check 1 of FREE_CHECKS_PLAN.md: could Medicare's 11-patient cut-off create
# the rise in the urogynecologist proportion by itself?

smallest_listed <- 11
cut_off_approaches <- c("Remove patients at random", "Fitted distribution",
                        "Higher first-year cut-off")

# ---- The cohort with patient counts ----

#' @noRd
add_surgeon_group <- function(volume_rows) {
  # designated minimally invasive surgeons count with the general OB/GYNs
  volume_rows |>
    dplyr::mutate(
      surgeon_group = dplyr::coalesce(
        four_group_names[match(.data$specialty_group, four_group_specialties)],
        four_group_names[4]
      ),
      is_urogynecologist = .data$surgeon_group %in% four_group_names[1:2]
    )
}

#' @noRd
build_patient_rows <- function(sling_rows, cohort_volume, known_totals = NULL,
                               verbose = TRUE) {
  check_table(sling_rows, c("Rndrng_NPI", "puf_year", "Place_Of_Srvc",
                            "Tot_Benes", "Tot_Srvcs"),
              c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"), "Sling rows")
  check_table(cohort_volume, c("Rndrng_NPI", "puf_year", "specialty_group",
                               "annual_sling_count"),
              c("Rndrng_NPI", "puf_year"), "Classified cohort")
  patient_rows <- sling_rows |>
    dplyr::inner_join(
      dplyr::select(cohort_volume, "Rndrng_NPI", "puf_year", "specialty_group"),
      by = c("Rndrng_NPI", "puf_year"), relationship = "many-to-one"
    ) |>
    dplyr::transmute(
      .data$Rndrng_NPI, .data$puf_year, .data$Place_Of_Srvc,
      .data$specialty_group, n_patients = as.numeric(.data$Tot_Benes),
      n_services = as.numeric(.data$Tot_Srvcs)
    ) |>
    add_surgeon_group()
  found_totals <- c(dplyr::n_distinct(patient_rows$Rndrng_NPI),
                    sum(patient_rows$n_services))
  assertthat::assert_that(
    found_totals[2] == sum(cohort_volume$annual_sling_count),
    msg = "Stop. The rows and the cohort have different numbers of services."
  )
  assertthat::assert_that(
    all(patient_rows$n_patients >= smallest_listed),
    msg = "Stop. Medicare lists no row under 11 patients, but one was found."
  )
  assertthat::assert_that(
    is.null(known_totals) || all(found_totals == known_totals),
    msg = paste0("Stop. Found ", found_totals[1], " physicians and ",
                 found_totals[2], " services, not the ", known_totals[1],
                 " and ", known_totals[2], " already reported.")
  )
  log_step("Cohort: ", found_totals[1], " physicians, ", found_totals[2],
           " services, ", nrow(patient_rows), " rows", verbose = verbose)
  patient_rows
}

#' @noRd
read_national_losses <- function(ascertainment_path, first_year, last_year,
                                 verbose = TRUE) {
  assertthat::assert_that(file.exists(ascertainment_path))
  yearly <- readr::read_csv(ascertainment_path, show_col_types = FALSE)
  check_table(yearly, c("year", "national_beneficiaries", "female_ffs_partB"),
              "year", "National totals")
  assertthat::assert_that(all(c(first_year, last_year) %in% yearly$year))
  kept_in <- function(column_name) {
    yearly[[column_name]][yearly$year == last_year] /
      yearly[[column_name]][yearly$year == first_year]
  }
  losses <- tibble::tibble(
    loss = c("National sling patients", "Women with fee-for-service Part B"),
    kept = c(kept_in("national_beneficiaries"), kept_in("female_ffs_partB"))
  )
  log_table(losses, "Proportion kept, the same for every surgeon", verbose)
  losses
}

# ---- What would stay visible after an equal loss ----

#' @noRd
expected_visible_patients <- function(n_patients, kept) {
  # exact mean of x * (x >= 11) when x is binomial(n_patients, kept)
  n_patients * kept *
    stats::pbinom(smallest_listed - 2, n_patients - 1, kept,
                  lower.tail = FALSE)
}

#' @noRd
visible_patients <- function(log_mean, log_size) {
  # exact mean of x * (x >= 11) when x is negative binomial
  size <- exp(log_size)
  exp(log_mean) * stats::pnbinom(
    smallest_listed - 2, size = size + 1,
    mu = exp(log_mean) * (size + 1) / size, lower.tail = FALSE
  )
}

#' @noRd
fit_cut_distribution <- function(n_patients,
                                 times = rep(1, length(n_patients))) {
  # negative binomial counted only from 11 patients up
  misfit <- function(settings) {
    size <- exp(settings[2])
    mean_patients <- exp(settings[1])
    log_seen <- stats::pnbinom(smallest_listed - 1, size = size,
                               mu = mean_patients, lower.tail = FALSE,
                               log.p = TRUE)
    log_each <- stats::dnbinom(n_patients, size = size, mu = mean_patients,
                               log = TRUE)
    total <- -sum(times * (log_each - log_seen))
    if (is.finite(total)) total else 1e10
  }
  stats::nlminb(
    c(log(stats::weighted.mean(n_patients, times)), 1), misfit,
    lower = c(log(0.5), -5), upper = c(log(500), 6)
  )$par
}

#' @noRd
fitted_visible_ratio <- function(n_patients, kept,
                                 times = rep(1, length(n_patients))) {
  settings <- fit_cut_distribution(n_patients, times)
  visible_patients(settings[1] + log(kept), settings[2]) /
    visible_patients(settings[1], settings[2])
}

#' @noRd
percent_urogynecologist <- function(visible_services, is_urogynecologist) {
  100 * sum(visible_services[is_urogynecologist]) / sum(visible_services)
}

#' @noRd
thinned_share <- function(first_rows, kept, times = rep(1, nrow(first_rows))) {
  percent_urogynecologist(
    times * first_rows$n_services / first_rows$n_patients *
      expected_visible_patients(first_rows$n_patients, kept),
    first_rows$is_urogynecologist
  )
}

#' @noRd
fitted_share <- function(first_rows, kept, times = rep(1, nrow(first_rows))) {
  group_rows <- split(seq_len(nrow(first_rows)), first_rows$surgeon_group)
  after_loss <- purrr::map_dbl(group_rows, function(positions) {
    in_use <- positions[times[positions] > 0]
    if (length(in_use) == 0) return(0)
    sum(times[in_use] * first_rows$n_services[in_use]) *
      fitted_visible_ratio(first_rows$n_patients[in_use], kept, times[in_use])
  })
  percent_urogynecologist(after_loss,
                          names(group_rows) %in% four_group_names[1:2])
}

#' @noRd
raised_cut_off_share <- function(first_rows, kept,
                                 times = rep(1, nrow(first_rows))) {
  still_listed <- first_rows$n_patients * kept >= smallest_listed - 1e-9
  percent_urogynecologist(times * first_rows$n_services * still_listed,
                          first_rows$is_urogynecologist)
}

#' @noRd
predict_visible_share <- function(first_rows, kept,
                                  times = rep(1, nrow(first_rows))) {
  tibble::tibble(
    approach = cut_off_approaches,
    share = c(thinned_share(first_rows, kept, times),
              fitted_share(first_rows, kept, times),
              raised_cut_off_share(first_rows, kept, times))
  )
}

#' @noRd
find_needed_loss <- function(first_rows, target_share, largest_loss = 0.9) {
  # the smallest equal loss that would give the whole rise by itself
  gap_after <- function(lost) thinned_share(first_rows, 1 - lost) - target_share
  tried_losses <- seq(0, largest_loss, by = 0.01)
  gaps <- purrr::map_dbl(tried_losses, gap_after)
  first_enough <- which(gaps >= 0)[1]
  if (is.na(first_enough)) return(NA_real_)
  if (first_enough == 1) return(0)
  100 * stats::uniroot(gap_after, tried_losses[first_enough - 1:0],
                       tol = 1e-9)$root
}

#' @noRd
resample_people <- function(row_people, n_resamples, seed) {
  # for each row, how often its physician was drawn: one column a resample
  people <- unique(row_people)
  row_positions <- match(row_people, people)
  set.seed(seed)
  purrr::map(seq_len(n_resamples), function(resample) {
    tabulate(sample.int(length(people), replace = TRUE),
             nbins = length(people))[row_positions]
  })
}

#' @noRd
read_cut_off <- function(pct_low, pct_high) {
  dplyr::case_when(
    pct_high < 25 ~ "The cut-off explains little of the rise",
    pct_low > 75 ~ "The cut-off could explain most of the rise",
    TRUE ~ "The cut-off could explain part of the rise"
  )
}

#' Could the 11-patient cut-off create the rise by itself?
#'
#' Medicare lists a surgeon only with 11 or more patients in a year. This check
#' takes the surgeons listed in `first_year`, gives every one of them the same
#' proportional loss of patients, and works out what proportion of the services
#' that stay visible would belong to urogynecologists. The rise this gives is
#' compared with the rise that was seen. Three ways are used: removing patients
#' at random, a negative binomial distribution fitted to each group, and a
#' higher cut-off in the first year. On made-up data where the cut-off was the
#' whole cause, the first two gave about 100% to 140% of the rise and the third
#' 129% to 196%, so the third is only an upper limit.
#'
#' @param patient_rows Tibble, one row a physician, year and place of service:
#'   `Rndrng_NPI`, `puf_year`, `Place_Of_Srvc`, `specialty_group`,
#'   `n_patients` (11 or more) and `n_services`.
#' @param losses Tibble with `loss`, a name, and `kept`, the proportion of
#'   patients kept (above 0, up to 1). The first row is the main version.
#' @param first_year,last_year The two years compared.
#' @param n_resamples How many times physicians are resampled for intervals.
#' @param seed Random seed, so the intervals can be repeated.
#' @param verbose `TRUE` logs inputs, steps and tables to the console.
#'
#' @return List of three tibbles. `rise`: a row for each loss and approach with
#'   the predicted and observed rise in percentage points and the predicted one
#'   as a percentage of the observed (95% interval). `needed_loss`: the equal
#'   loss, in percent, that would give the whole rise, `NA` if even 90% would
#'   not. `reading`: the sentence fixed in the plan.
#'
#' @importFrom assertthat assert_that is.count is.number
#' @importFrom dplyr mutate filter bind_rows case_when
#' @importFrom purrr map map_dbl pmap
#' @importFrom stats pbinom pnbinom dnbinom nlminb uniroot quantile
#' @importFrom tibble tibble
#'
#' @examples
#' # 60 busy urogynecologists. 60 urologists near the cut-off, 20 of whom are
#' # still listed in 2023
#' toy_rows <- tibble::tibble(
#'   Rndrng_NPI = as.character(c(1:120, 1:60, 61:80)),
#'   puf_year = rep(c(2013L, 2023L), c(120, 80)), Place_Of_Srvc = "F",
#'   specialty_group = c(rep("URPS (OB/GYN)", 60), rep("Urology", 60),
#'                       rep("URPS (OB/GYN)", 60), rep("Urology", 20)),
#'   n_patients = c(rep(30, 60), rep(12, 60), rep(30, 60), rep(12, 20)),
#'   n_services = n_patients
#' )
#'
#' # Example 1: nobody loses patients, so the cut-off explains nothing
#' check_cut_off(
#'   patient_rows = toy_rows, losses = tibble::tibble(loss = "None", kept = 1),
#'   first_year = 2013, last_year = 2023, n_resamples = 20, seed = 1,
#'   verbose = FALSE
#' )$rise$predicted_rise
#' #> [1] 0 0 0
#'
#' # Example 2: a 15% loss takes many urologists under 11 patients
#' check_cut_off(
#'   patient_rows = toy_rows,
#'   losses = tibble::tibble(loss = "15%", kept = .85),
#'   first_year = 2013, last_year = 2023, n_resamples = 20, seed = 1,
#'   verbose = FALSE
#' )$rise$predicted_rise[1] > 5
#' #> [1] TRUE
#'
#' # Example 3: two losses, with the log in the console
#' check_cut_off(
#'   patient_rows = toy_rows,
#'   losses = tibble::tibble(loss = c("5%", "20%"), kept = c(.95, .8)),
#'   first_year = 2013, last_year = 2023, n_resamples = 50, seed = 57288,
#'   verbose = TRUE
#' )$reading
#' @export
check_cut_off <- function(patient_rows, losses, first_year = 2013,
                          last_year = 2023, n_resamples = 1000, seed = 57288,
                          verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    is.data.frame(patient_rows), is.data.frame(losses),
    assertthat::is.number(first_year), assertthat::is.number(last_year),
    first_year < last_year, assertthat::is.count(n_resamples),
    assertthat::is.number(seed)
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
           last_year, ", ", nrow(losses), " losses, ", n_resamples,
           " resamples, seed ", seed, verbose = verbose)

  # The rise that was seen
  both_years <- patient_rows |>
    add_surgeon_group() |>
    dplyr::filter(.data$puf_year %in% c(first_year, last_year))
  in_first <- both_years$puf_year == first_year
  first_rows <- both_years[in_first, ]
  last_rows <- both_years[!in_first, ]
  assertthat::assert_that(nrow(first_rows) > 0, nrow(last_rows) > 0,
                          msg = "Both years need rows")
  share_of <- function(year_rows, times) {
    percent_urogynecologist(times * year_rows$n_services,
                            year_rows$is_urogynecologist)
  }
  first_share <- share_of(first_rows, 1)
  last_share <- share_of(last_rows, 1)
  log_step("Seen: ", round(first_share, 1), "% to ", round(last_share, 1), "%",
           verbose = verbose)

  # The rise that an equal loss would give, then the same in each resample
  predict_rises <- function(times) {
    first_times <- times[in_first]
    share_before <- share_of(first_rows, first_times)
    observed <- share_of(last_rows, times[!in_first]) - share_before
    predicted <- purrr::map(losses$kept, function(kept) {
      predict_visible_share(first_rows, kept, first_times)$share - share_before
    }) |>
      unlist()
    list(predicted = predicted, pct = 100 * predicted / observed)
  }
  as_seen <- predict_rises(rep(1, nrow(both_years)))
  resampled <- resample_people(both_years$Rndrng_NPI, n_resamples, seed) |>
    purrr::map(function(times) predict_rises(times)$pct)
  resampled <- do.call(rbind, resampled)
  log_step("Finished ", n_resamples, " resamples", verbose = verbose)
  limits <- purrr::map(seq_len(ncol(resampled)), function(position) {
    stats::quantile(resampled[, position], c(.025, .975), names = FALSE,
                    na.rm = TRUE)
  })
  rise <- tibble::tibble(
    loss = rep(losses$loss, each = length(cut_off_approaches)),
    pct_lost = rep(100 * (1 - losses$kept), each = length(cut_off_approaches)),
    approach = rep(cut_off_approaches, nrow(losses)),
    observed_rise = last_share - first_share,
    predicted_rise = as_seen$predicted, pct_of_rise = as_seen$pct,
    pct_low = purrr::map_dbl(limits, 1), pct_high = purrr::map_dbl(limits, 2)
  )
  needed_loss <- tibble::tibble(
    loss_needed_pct = find_needed_loss(first_rows, last_share)
  )
  reading <- read_cut_off(rise$pct_low[1], rise$pct_high[1])
  log_table(rise, "Rise the cut-off alone would give", verbose)
  log_table(needed_loss, "Equal loss needed for the whole rise", verbose)
  log_step("Reading: ", reading, verbose = verbose)
  list(rise = rise, needed_loss = needed_loss, reading = reading)
}
