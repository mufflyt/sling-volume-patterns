# Does the result depend on when a surgeon starts to count as a
# urogynecologist? Follows CERTIFICATION_TIMING_PLAN.md.

first_certificate_year <- 2013
timing_rules <- c(
  fixed = "Certified in any year (main analysis)",
  same_year = "From the calendar year of certification",
  next_year = "From the first full year after certification"
)
timing_unknown <- c(
  none = "Not needed", earliest = "Earliest: 2013",
  drawn = "Drawn from known years and board totals",
  latest = "Latest: never during the study"
)
followup_versions <- c(
  "Certified in any year (as in the paper)",
  "By status at the end of 2014, unknown years left out",
  "By status at the end of 2014, unknown years counted as certified",
  "By status at the end of 2014, unknown years counted as not certified"
)

# ---- Years ----

#' @noRd
read_urology_totals <- function(totals_path, verbose = TRUE) {
  assertthat::assert_that(file.exists(totals_path))
  urology_totals <- readr::read_csv(totals_path, show_col_types = FALSE)
  check_table(urology_totals, c("year", "n_certificates"), "year",
              "Urology certificates")
  assertthat::assert_that(all(urology_totals$year >= first_certificate_year),
                          all(urology_totals$n_certificates > 0))
  log_step("Read ", totals_path, ": ", sum(urology_totals$n_certificates),
           " certificates", verbose = verbose)
  urology_totals
}

#' @noRd
add_urology_years <- function(certification_years, urology_path,
                              verbose = TRUE) {
  if (is.na(urology_path) || urology_path == "") {
    log_step("No file with urology's certification years, so all of them ",
             "are unknown", verbose = verbose)
    return(certification_years)
  }
  assertthat::assert_that(file.exists(urology_path),
                          msg = paste("Not found:", urology_path))
  urology_years <- readr::read_csv(
    urology_path, show_col_types = FALSE,
    col_types = readr::cols(npi = readr::col_character(),
                            cert_year = readr::col_double(),
                            .default = readr::col_character())
  ) |>
    dplyr::select("npi", "cert_year")
  check_table(urology_years, c("npi", "cert_year"), "npi", "Urology years")
  assertthat::assert_that(
    all(urology_years$cert_year >= first_certificate_year),
    msg = paste("Stop. A year is before 2013, when the first urogynecology",
                "certificates came. It may be the first urology certificate.")
  )
  log_step("Urology certification years from the board: ",
           nrow(urology_years), verbose = verbose)
  dplyr::bind_rows(
    dplyr::anti_join(certification_years, urology_years, by = "npi"),
    urology_years
  )
}

#' @noRd
list_certified_people <- function(volume_rows, certification_years) {
  assertthat::assert_that(!anyDuplicated(certification_years$npi))
  volume_rows |>
    dplyr::filter(.data$specialty_group %in% four_group_specialties[1:2]) |>
    dplyr::summarise(
      board = ifelse(any(.data$specialty_group == four_group_specialties[1]),
                     "OB/GYN", "Urology"),
      .by = "Rndrng_NPI"
    ) |>
    dplyr::rename(npi = "Rndrng_NPI") |>
    dplyr::left_join(certification_years, by = "npi",
                     relationship = "one-to-one") |>
    dplyr::mutate(cert_year = as.numeric(.data$cert_year)) |>
    dplyr::arrange(.data$npi)
}

#' @noRd
fill_unknown_years <- function(certified_people,
                               unknown = c("earliest", "drawn", "latest"),
                               urology_totals) {
  unknown <- match.arg(unknown)
  is_unknown <- is.na(certified_people$cert_year)
  if (unknown != "drawn") {
    certified_people$cert_year[is_unknown] <- ifelse(
      unknown == "earliest", first_certificate_year, Inf
    )
    return(certified_people)
  }
  is_obgyn <- certified_people$board == "OB/GYN"
  known_obgyn <- certified_people$cert_year[is_obgyn & !is_unknown]
  n_obgyn <- sum(is_obgyn & is_unknown)
  n_urology <- sum(!is_obgyn & is_unknown)
  if (n_obgyn > 0) {
    assertthat::assert_that(length(known_obgyn) > 0,
                            msg = "No known OB/GYN year to draw from")
    # sample.int, because sample() reads one number as a range
    certified_people$cert_year[is_obgyn & is_unknown] <- known_obgyn[
      sample.int(length(known_obgyn), n_obgyn, replace = TRUE)
    ]
  }
  if (n_urology > 0) {
    certified_people$cert_year[!is_obgyn & is_unknown] <- urology_totals$year[
      sample.int(nrow(urology_totals), n_urology, replace = TRUE,
                 prob = urology_totals$n_certificates)
    ]
  }
  certified_people
}

#' @noRd
counts_as_certified <- function(row_years, cert_years, rule) {
  switch(rule,
         fixed = rep(TRUE, length(row_years)),
         same_year = row_years >= cert_years,
         next_year = row_years > cert_years)
}

#' @noRd
apply_timing_rule <- function(volume_rows, certified_people,
                              rule = c("fixed", "same_year", "next_year")) {
  rule <- match.arg(rule)
  cert_years <- certified_people$cert_year[
    match(volume_rows$Rndrng_NPI, certified_people$npi)
  ]
  is_uro <- volume_rows$specialty_group %in% four_group_specialties[1:2]
  assertthat::assert_that(!anyNA(cert_years[is_uro]),
                          msg = "Fill the unknown years first")
  too_early <- is_uro & !dplyr::coalesce(
    counts_as_certified(volume_rows$puf_year, cert_years, rule), TRUE
  )
  volume_rows |>
    dplyr::mutate(specialty_group = dplyr::case_when(
      too_early & .data$specialty_group == four_group_specialties[1] ~
        four_group_specialties[4],
      too_early ~ four_group_specialties[3],
      TRUE ~ .data$specialty_group
    ))
}

# ---- Yearly share and its change ----

#' @noRd
timed_share_by_year <- function(volume_rows, is_uro, times, years) {
  weights <- times * volume_rows$n_services
  purrr::map_dbl(years, function(year) {
    in_year <- volume_rows$puf_year == year
    100 * sum(weights[in_year & is_uro]) / sum(weights[in_year])
  })
}

#' @noRd
list_timing_versions <- function() {
  dplyr::bind_rows(
    tibble::tibble(rule = "fixed", unknown = "none"),
    tidyr::expand_grid(rule = c("same_year", "next_year"),
                       unknown = c("earliest", "drawn", "latest"))
  )
}

#' @noRd
calculate_timing_version <- function(volume_rows, certified_people,
                                     urology_totals, rule, unknown, all_times,
                                     years, seed) {
  person_of_row <- match(volume_rows$Rndrng_NPI, certified_people$npi)
  is_listed <- volume_rows$specialty_group %in% four_group_specialties[1:2]
  flag_rows <- function() {
    people <- if (unknown == "none") {
      dplyr::mutate(certified_people, cert_year = first_certificate_year)
    } else {
      fill_unknown_years(certified_people, unknown, urology_totals)
    }
    is_listed & dplyr::coalesce(counts_as_certified(
      volume_rows$puf_year, people$cert_year[person_of_row], rule
    ), FALSE)
  }
  once <- rep(1, nrow(volume_rows))
  set.seed(seed)
  if (unknown == "drawn") {
    # each resample gets its own draw; the estimate is the average of the draws
    flags <- purrr::map(all_times, \(times) flag_rows())
    shares <- purrr::map(flags, function(is_uro) {
      timed_share_by_year(volume_rows, is_uro, once, years)
    })
    estimate <- colMeans(do.call(rbind, shares))
    resampled <- purrr::map2(all_times, flags, function(times, is_uro) {
      timed_share_by_year(volume_rows, is_uro, times, years)
    })
  } else {
    is_uro <- flag_rows()
    estimate <- timed_share_by_year(volume_rows, is_uro, once, years)
    resampled <- purrr::map(all_times, function(times) {
      timed_share_by_year(volume_rows, is_uro, times, years)
    })
  }
  list(estimate = estimate, resampled = do.call(rbind, resampled))
}

#' @noRd
read_timing <- function(change_rows, main_start = 2016) {
  main_rows <- dplyr::filter(change_rows, .data$from == main_start)
  is_up <- main_rows$low > 0
  is_latest <- main_rows$unknown_years == timing_unknown["latest"]
  period <- paste("The increase after", main_start)
  dplyr::case_when(
    all(is_up) ~ paste(period, "doesn't depend on when surgeons are counted"),
    all(is_up[!is_latest]) ~
      paste(period, "holds unless most unknown years are late"),
    TRUE ~ paste(period, "depends on when surgeons are counted")
  )
}

#' Check whether the result depends on when certification starts to count
#'
#' The paper counts a surgeon as a urogynecologist in every year if ever
#' certified. This compares that rule with counting from the calendar year of
#' certification and from the first full year after it. Unknown years are set
#' to the earliest possible year, drawn at random, or set to never. Before
#' certification, a surgeon counts as a generalist of the same specialty.
#'
#' @param volume_rows Tibble with `Rndrng_NPI`, `puf_year`, `specialty_group`
#'   and `n_services`, one row a physician and year.
#' @param certification_years Tibble with `npi` and `cert_year`, one row a
#'   physician. Certified physicians who are not in it have an unknown year.
#' @param urology_totals Tibble with `year` and `n_certificates`, the national
#'   totals that unknown urology years are drawn from.
#' @param start_years Years to measure the change from. The last is the main
#'   one and is also used for the sources of the change.
#' @param last_year The year to measure the change to.
#' @param n_resamples How many times physicians are resampled.
#' @param seed Random seed, so the intervals can be repeated.
#' @param verbose `TRUE` logs inputs, steps and tables to the console.
#'
#' @return Named list: `yearly_share` (percent by rule, treatment of unknown
#'   years, and year), `change` (percentage points with a 95% interval),
#'   `sources` (points by type of surgeon), `years_known` (percent of each
#'   board with a year) and `reading`.
#'
#' @importFrom assertthat assert_that is.count is.number
#' @importFrom dplyr filter mutate summarise bind_rows case_when coalesce
#' @importFrom purrr map map2 map_dbl pmap
#' @importFrom stats quantile
#' @importFrom tibble tibble
#' @importFrom tidyr expand_grid
#'
#' @examples
#' toy_rows <- tibble::tribble(
#'   ~Rndrng_NPI, ~puf_year, ~specialty_group, ~n_services,
#'   "1", 2016L, "URPS (OB/GYN)", 20, "1", 2023L, "URPS (OB/GYN)", 20,
#'   "2", 2016L, "URPS (OB/GYN)", 20, "2", 2023L, "URPS (OB/GYN)", 20,
#'   "3", 2016L, "Urology", 20
#' )
#' toy_years <- tibble::tibble(npi = c("1", "2"), cert_year = c(2013, 2020))
#' toy_totals <- tibble::tibble(year = 2013, n_certificates = 1)
#'
#' # Example 1: 66.7% to 100% if ever certified counts, but 33.3% to 100% if
#' # the second surgeon counts only from 2020
#' check_certification_timing(
#'   volume_rows = toy_rows, certification_years = toy_years,
#'   urology_totals = toy_totals, start_years = 2016, last_year = 2023,
#'   n_resamples = 20, seed = 1, verbose = FALSE
#' )$change$change
#' #> [1] 33.3 66.7 66.7 66.7 66.7 66.7 66.7  (rounded)
#'
#' # Example 2: with the second surgeon's year unknown, "earliest" and
#' # "latest" give the two ends
#' check_certification_timing(
#'   volume_rows = toy_rows, certification_years = toy_years[1, ],
#'   urology_totals = toy_totals, start_years = 2016, last_year = 2023,
#'   n_resamples = 20, seed = 1, verbose = FALSE
#' )$change[c("unknown_years", "change")]
#' #> earliest 33.3, latest 16.7  (rounded)
#'
#' # Example 3: how many years are known, with the log in the console
#' check_certification_timing(
#'   volume_rows = toy_rows, certification_years = toy_years[1, ],
#'   urology_totals = toy_totals, start_years = 2016, last_year = 2023,
#'   n_resamples = 50, seed = 57288, verbose = TRUE
#' )$years_known
#' #> OB/GYN 50
#' @export
check_certification_timing <- function(volume_rows, certification_years,
                                       urology_totals,
                                       start_years = c(2014, 2015, 2016),
                                       last_year = 2023, n_resamples = 1000,
                                       seed = 57288, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    is.data.frame(volume_rows), is.data.frame(certification_years),
    is.data.frame(urology_totals), is.numeric(start_years),
    assertthat::is.number(last_year), all(start_years < last_year),
    assertthat::is.count(n_resamples), assertthat::is.number(seed)
  )
  check_table(volume_rows, c("Rndrng_NPI", "puf_year", "specialty_group",
                             "n_services"),
              c("Rndrng_NPI", "puf_year"), "Volume rows")
  log_step("Inputs: ", nrow(volume_rows), " rows, ",
           nrow(certification_years), " known years, change to ", last_year,
           " from ", paste(start_years, collapse = ", "), ", ", n_resamples,
           " resamples, seed ", seed, verbose = verbose)
  years <- sort(unique(volume_rows$puf_year))
  assertthat::assert_that(all(c(start_years, last_year) %in% years))
  certified_people <- list_certified_people(volume_rows, certification_years)
  years_known <- dplyr::summarise(
    certified_people, pct_known = 100 * mean(!is.na(.data$cert_year)),
    .by = "board"
  )
  log_table(years_known, "Certification years known", verbose)

  versions <- list_timing_versions()
  all_times <- resample_people(volume_rows$Rndrng_NPI, n_resamples, seed)
  calculated <- purrr::pmap(versions, function(rule, unknown) {
    log_step("Counting: ", timing_rules[[rule]], "; unknown years: ",
             timing_unknown[[unknown]], verbose = verbose)
    calculate_timing_version(volume_rows, certified_people, urology_totals,
                             rule, unknown, all_times, years, seed)
  })
  label_rows <- function(position, version_rows) {
    dplyr::mutate(
      version_rows, rule = timing_rules[[versions$rule[position]]],
      unknown_years = timing_unknown[[versions$unknown[position]]],
      .before = 1
    )
  }
  yearly_share <- purrr::imap(calculated, function(version, position) {
    label_rows(position, tibble::tibble(
      year = years, pct_urogynecologist = version$estimate
    ))
  }) |>
    dplyr::bind_rows()
  change <- purrr::imap(calculated, function(version, position) {
    last_position <- match(last_year, years)
    purrr::map(start_years, function(start_year) {
      start_position <- match(start_year, years)
      differences <- version$resampled[, last_position] -
        version$resampled[, start_position]
      tibble::tibble(
        from = start_year, to = last_year,
        change = version$estimate[last_position] -
          version$estimate[start_position],
        low = stats::quantile(differences, .025, names = FALSE, na.rm = TRUE),
        high = stats::quantile(differences, .975, names = FALSE, na.rm = TRUE)
      )
    }) |>
      dplyr::bind_rows() |>
      label_rows(position = position)
  }) |>
    dplyr::bind_rows()

  # a random draw has no single list of sources, so only the ends are split
  main_start <- max(start_years)
  sources <- purrr::map(which(versions$unknown != "drawn"), function(position) {
    unknown <- versions$unknown[position]
    people <- fill_unknown_years(
      certified_people, if (unknown == "none") "earliest" else unknown,
      urology_totals
    )
    apply_timing_rule(volume_rows, people, versions$rule[position]) |>
      split_rise_by(main_start, last_year, "surgeon_group", n_resamples, seed,
                    FALSE) |>
      dplyr::select(-"n_physicians") |>
      label_rows(position = position)
  }) |>
    dplyr::bind_rows()
  reading <- tibble::tibble(reading = read_timing(change, main_start))
  log_table(yearly_share, "Yearly share", verbose)
  log_table(change, "Change by rule", verbose)
  log_table(sources, paste("Sources of the change from", main_start), verbose)
  log_step(reading$reading, verbose = verbose)
  list(yearly_share = yearly_share, change = change, sources = sources,
       years_known = years_known, reading = reading)
}

# ---- Follow-up by status at the end of 2014 ----

#' @noRd
split_status_2014 <- function(traced_rows, certification_years,
                              baseline_end = 2014) {
  obgyn_rows <- traced_rows |>
    dplyr::filter(.data$training == "OB/GYN") |>
    dplyr::left_join(
      dplyr::select(certification_years, "npi", "cert_year"),
      by = c("Rndrng_NPI" = "npi"), relationship = "one-to-one"
    )
  # NA only for a urogynecologist whose year is unknown
  by_then <- ifelse(obgyn_rows$is_urogynecologist,
                    obgyn_rows$cert_year <= baseline_end, FALSE)
  with_status <- function(status) {
    obgyn_rows |>
      dplyr::mutate(is_urogynecologist = status) |>
      dplyr::filter(!is.na(.data$is_urogynecologist)) |>
      dplyr::select(-"cert_year")
  }
  stats::setNames(list(
    with_status(obgyn_rows$is_urogynecologist), with_status(by_then),
    with_status(dplyr::coalesce(by_then, TRUE)),
    with_status(dplyr::coalesce(by_then, FALSE))
  ), followup_versions)
}

#' @noRd
compare_status_2014 <- function(traced_rows, certification_years,
                                baseline_end = 2014, verbose = TRUE) {
  ratios <- split_status_2014(traced_rows, certification_years,
                              baseline_end) |>
    purrr::map(function(version_rows) {
      model_rows <- dplyr::mutate(version_rows,
                                  has_outcome = .data$kept_visible)
      fit_one_group_ratio(
        model_rows,
        "is_urogynecologist + splines::ns(log2(baseline_volume), df = 3)",
        4, 0.95
      ) |>
        dplyr::mutate(
          pct_certified_visible = 100 * mean(model_rows$has_outcome[
            model_rows$is_urogynecologist
          ]),
          pct_others_visible = 100 * mean(model_rows$has_outcome[
            !model_rows$is_urogynecologist
          ])
        )
    }) |>
    dplyr::bind_rows(.id = "version")
  log_table(ratios, "Follow-up by certification status", verbose)
  ratios
}

#' @noRd
read_followup_timing <- function(ratios) {
  holds <- all(dplyr::coalesce(ratios$conf_low[-1] > 1, FALSE))
  if (holds) {
    "The difference doesn't come from counting later certificates"
  } else {
    "Later certification may explain part of the difference"
  }
}

# ---- From files to tables ----

#' @noRd
check_timing_guards <- function(timing_tables, known_rise,
                                known_ratio, min_pct_known = 90) {
  fixed_share <- timing_tables$yearly_share |>
    dplyr::filter(.data$rule == timing_rules[["fixed"]])
  rise <- fixed_share$pct_urogynecologist[fixed_share$year == 2023] -
    fixed_share$pct_urogynecologist[fixed_share$year == 2013]
  assertthat::assert_that(
    round(rise, 1) == known_rise,
    msg = paste0("Stop. The rise is ", round(rise, 1), " points, not the ",
                 known_rise, " already reported.")
  )
  found_ratio <- unlist(
    timing_tables$followup[1, c("risk_ratio", "conf_low", "conf_high")]
  )
  assertthat::assert_that(
    isTRUE(all.equal(unname(round(found_ratio, 1)), known_ratio)),
    msg = paste("Stop. The follow-up ratio is",
                paste(round(found_ratio, 2), collapse = ", "),
                "not the one already reported.")
  )
  pct_known <- timing_tables$years_known$pct_known[
    timing_tables$years_known$board == "OB/GYN"
  ]
  assertthat::assert_that(
    pct_known >= min_pct_known,
    msg = paste0("Stop. Only ", round(pct_known, 1),
                 "% of certified OB/GYNs have a year.")
  )
  TRUE
}

#' @noRd
run_certification_timing <- function(input_paths, roster_paths,
                                     urology_path = NA_character_,
                                     step = c("trial", "full"),
                                     totals_path = paste0(
                                       "inputs/urology_certificates_",
                                       "by_year.csv"
                                     ),
                                     known_totals = c(1507, 139296),
                                     known_rise = 16.4,
                                     known_ratio = c(2, 1.5, 2.7),
                                     n_resamples = 1000, seed = 57288,
                                     verbose = TRUE) {
  step <- match.arg(step)
  assertthat::assert_that(is.character(roster_paths),
                          length(roster_paths) > 0,
                          msg = "Give the ABOG rosters that hold dates")
  log_step("Inputs: step ", step, ", ", length(roster_paths),
           " rosters for dates, database not needed", verbose = verbose)
  urology_totals <- read_urology_totals(totals_path, verbose)
  volume_rows <- sum_physician_years(
    load_patient_rows(input_paths, known_totals, verbose)
  )
  cohort_volume <- build_generalist_cohort(input_paths, verbose)$cohort_volume
  traced_rows <- define_traced_groups(cohort_volume, 2013:2014, 2022:2023,
                                      verbose)
  if (step == "trial") {
    set.seed(seed)
    few_people <- sample(unique(volume_rows$Rndrng_NPI),
                         min(300, dplyr::n_distinct(volume_rows$Rndrng_NPI)))
    volume_rows <- dplyr::filter(volume_rows,
                                 .data$Rndrng_NPI %in% few_people)
    n_resamples <- min(50, n_resamples)
  }
  wanted_ids <- unique(c(
    volume_rows$Rndrng_NPI[
      volume_rows$specialty_group == four_group_specialties[1]
    ],
    traced_rows$Rndrng_NPI[traced_rows$is_urogynecologist &
                             traced_rows$training == "OB/GYN"]
  ))
  certification_years <- pick_certification_years(roster_paths, wanted_ids,
                                                  verbose) |>
    add_urology_years(urology_path, verbose)
  timing_tables <- check_certification_timing(
    volume_rows, certification_years, urology_totals, c(2014, 2015, 2016),
    2023, n_resamples, seed, verbose
  )
  timing_tables$followup <- compare_status_2014(
    traced_rows, certification_years, 2014, verbose
  )
  timing_tables$followup_reading <- tibble::tibble(
    reading = read_followup_timing(timing_tables$followup)
  )
  if (step == "full") {
    check_timing_guards(timing_tables, known_rise, known_ratio)
    log_step("The paper's rise and follow-up ratio came back",
             verbose = verbose)
  }
  tables_folder <- file.path(input_paths$tables_folder,
                             "certification_timing",
                             if (step == "trial") "trial" else "")
  purrr::iwalk(timing_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the ", step, " step", verbose = verbose)
  invisible(timing_tables)
}
