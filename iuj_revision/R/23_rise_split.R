# Check 2 of FREE_CHECKS_PLAN.md: how much of the rise came from surgeons who
# are no longer observed, newly observed, did more or fewer slings, or changed
# group? The parts add up to the rise exactly.

rise_parts <- c("No longer observed", "Newly observed",
                "Observed in both years", "Changed group")

#' @noRd
build_people_periods <- function(volume_rows, first_years, last_years) {
  volume_rows |>
    dplyr::filter(.data$puf_year %in% c(first_years, last_years)) |>
    dplyr::mutate(period = ifelse(.data$puf_year %in% first_years, "first",
                                  "last")) |>
    dplyr::arrange(.data$puf_year) |>
    dplyr::summarise(
      urogynecologist_services = sum(.data$n_services[
        .data$is_urogynecologist
      ]),
      all_services = sum(.data$n_services),
      surgeon_group = dplyr::last(.data$surgeon_group),
      .by = c("Rndrng_NPI", "period")
    ) |>
    tidyr::pivot_wider(
      names_from = "period",
      values_from = c("urogynecologist_services", "all_services",
                      "surgeon_group")
    )
}

#' @noRd
build_rise_pieces <- function(volume_rows, first_years, last_years) {
  # one row a physician and part, with the change in urogynecologists'
  # services and in all services that belongs to that part
  people <- build_people_periods(volume_rows, first_years, last_years)
  only_first <- people |>
    dplyr::filter(is.na(.data$all_services_last)) |>
    dplyr::transmute(
      .data$Rndrng_NPI, surgeon_group = .data$surgeon_group_first,
      part = rise_parts[1], change_urps = -.data$urogynecologist_services_first,
      change_all = -.data$all_services_first
    )
  only_last <- people |>
    dplyr::filter(is.na(.data$all_services_first)) |>
    dplyr::transmute(
      .data$Rndrng_NPI, surgeon_group = .data$surgeon_group_last,
      part = rise_parts[2], change_urps = .data$urogynecologist_services_last,
      change_all = .data$all_services_last
    )
  in_both <- people |>
    dplyr::filter(!is.na(.data$all_services_first),
                  !is.na(.data$all_services_last)) |>
    dplyr::mutate(
      surgeon_group = .data$surgeon_group_last,
      urps_first = .data$urogynecologist_services_first /
        .data$all_services_first,
      urps_last = .data$urogynecologist_services_last /
        .data$all_services_last
    )
  volume_part <- in_both |>
    dplyr::transmute(
      .data$Rndrng_NPI, .data$surgeon_group, part = rise_parts[3],
      change_all = .data$all_services_last - .data$all_services_first,
      change_urps = .data$change_all * (.data$urps_first + .data$urps_last) / 2
    )
  group_part <- in_both |>
    dplyr::filter(.data$urps_first != .data$urps_last) |>
    dplyr::transmute(
      .data$Rndrng_NPI, .data$surgeon_group, part = rise_parts[4],
      change_all = 0,
      change_urps = (.data$urps_last - .data$urps_first) *
        (.data$all_services_first + .data$all_services_last) / 2
    )
  list(
    pieces = dplyr::bind_rows(only_first, only_last, volume_part, group_part),
    people = people |>
      dplyr::mutate(dplyr::across(dplyr::where(is.numeric),
                                  \(count) dplyr::coalesce(count, 0)))
  )
}

#' @noRd
estimate_pieces <- function(pieces, people, cell_names, times_drawn) {
  # times_drawn is named by physician; each part is a share of the change
  people_times <- times_drawn[people$Rndrng_NPI]
  total_of <- function(column_name) sum(people_times * people[[column_name]])
  all_first <- total_of("all_services_first")
  all_last <- total_of("all_services_last")
  share_first <- total_of("urogynecologist_services_first") / all_first
  share_last <- total_of("urogynecologist_services_last") / all_last
  piece_times <- times_drawn[pieces$Rndrng_NPI]
  cell_sums <- rowsum(
    cbind(piece_times * pieces$change_urps, piece_times * pieces$change_all),
    cell_names, reorder = FALSE
  )
  100 * ((cell_sums[, 1] - share_first * cell_sums[, 2]) / all_last +
           (cell_sums[, 1] - share_last * cell_sums[, 2]) / all_first) / 2
}

#' Split the rise in the urogynecologist proportion into its sources
#'
#' Every physician's contribution to the change in the proportion of services
#' performed by urogynecologists is calculated and added up by group and part:
#' no longer observed, newly observed, observed in both years, and changed
#' group. The parts add up to the change exactly. "No longer observed" means
#' under 11 Medicare sling patients, not retired.
#'
#' @param volume_rows Tibble with `Rndrng_NPI`, `puf_year`, `specialty_group`
#'   and `n_services`.
#' @param first_years,last_years Years at the start and at the end. Two or more
#'   years are added together.
#' @param n_resamples How many times physicians are resampled for intervals.
#' @param seed Random seed, so the intervals can be repeated.
#' @param verbose `TRUE` logs inputs, steps and the table to the console.
#'
#' @return Tibble, one row a group and part: `surgeon_group`, `part`,
#'   `n_physicians`, `points` (percentage points of the rise), `low` and `high`
#'   (95% interval). Counts are not hidden: pass it through
#'   `hide_split_counts()` before it is written.
#'
#' @importFrom assertthat assert_that is.count is.number
#' @importFrom dplyr filter mutate summarise transmute bind_rows last across
#' @importFrom purrr map
#' @importFrom stats quantile setNames
#' @importFrom tidyr pivot_wider
#'
#' @examples
#' toy_rows <- tibble::tribble(
#'   ~Rndrng_NPI, ~puf_year, ~specialty_group, ~n_services,
#'   "1", 2013L, "URPS (OB/GYN)", 20,
#'   "1", 2023L, "URPS (OB/GYN)", 20,
#'   "2", 2013L, "Urology", 20,
#'   "3", 2013L, "General OB/GYN", 20,
#'   "3", 2023L, "General OB/GYN", 20
#' )
#'
#' # Example 1: the whole rise, 33.3% to 50%, comes from the urologist who left
#' split_rise(
#'   volume_rows = toy_rows, first_years = 2013, last_years = 2023,
#'   n_resamples = 20, seed = 1, verbose = FALSE
#' )$points
#' #> [1]  0.0 16.7  0.0  (rounded)
#'
#' # Example 2: the same years the other way round give the opposite sign
#' sum(split_rise(
#'   volume_rows = toy_rows, first_years = 2023, last_years = 2013,
#'   n_resamples = 20, seed = 1, verbose = FALSE
#' )$points)
#' #> [1] -16.7  (rounded)
#'
#' # Example 3: two years at each end, with the log in the console
#' split_rise(
#'   volume_rows = toy_rows, first_years = 2013:2014, last_years = 2022:2023,
#'   n_resamples = 50, seed = 57288, verbose = TRUE
#' )
#' @export
split_rise <- function(volume_rows, first_years = 2013, last_years = 2023,
                       n_resamples = 1000, seed = 57288, verbose = TRUE) {
  split_rise_by(volume_rows, first_years, last_years,
                c("surgeon_group", "part"), n_resamples, seed, verbose)
}

#' @noRd
split_rise_by <- function(volume_rows, first_years, last_years, cell_columns,
                          n_resamples = 1000, seed = 57288, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    is.data.frame(volume_rows), is.numeric(first_years),
    is.numeric(last_years), !any(first_years %in% last_years),
    assertthat::is.count(n_resamples), assertthat::is.number(seed)
  )
  check_table(volume_rows, c("Rndrng_NPI", "puf_year", "specialty_group",
                             "n_services"),
              setdiff(names(volume_rows), c("n_services", "n_patients")),
              "Volume rows")
  log_step("Inputs: ", nrow(volume_rows), " rows, ",
           paste(first_years, collapse = " and "), " against ",
           paste(last_years, collapse = " and "), ", by ",
           paste(cell_columns, collapse = " and "), ", ", n_resamples,
           " resamples, seed ", seed, verbose = verbose)
  built <- build_rise_pieces(add_surgeon_group(volume_rows), first_years,
                             last_years)
  pieces <- built$pieces |>
    dplyr::arrange(match(.data$surgeon_group, four_group_names),
                   match(.data$part, rise_parts))
  people <- built$people
  assertthat::assert_that(sum(people$all_services_first) > 0,
                          sum(people$all_services_last) > 0,
                          msg = "Both ends need services")
  cell_names <- do.call(paste, c(pieces[cell_columns], sep = "|"))
  estimate_for <- function(times) {
    estimate_pieces(pieces, people, cell_names,
                    stats::setNames(times, people$Rndrng_NPI))
  }
  as_seen <- estimate_for(rep(1, nrow(people)))
  resampled <- do.call(rbind, purrr::map(
    resample_people(people$Rndrng_NPI, n_resamples, seed), estimate_for
  ))
  observed_rise <- 100 * (
    sum(people$urogynecologist_services_last) / sum(people$all_services_last) -
      sum(people$urogynecologist_services_first) /
      sum(people$all_services_first)
  )
  assertthat::assert_that(
    abs(sum(as_seen) - observed_rise) < 1e-8,
    msg = "Stop. The parts do not add up to the rise."
  )
  sources <- pieces |>
    dplyr::summarise(n_physicians = dplyr::n_distinct(.data$Rndrng_NPI),
                     .by = dplyr::all_of(cell_columns)) |>
    dplyr::mutate(
      points = unname(as_seen),
      low = apply(resampled, 2, stats::quantile, .025, names = FALSE,
                  na.rm = TRUE),
      high = apply(resampled, 2, stats::quantile, .975, names = FALSE,
                   na.rm = TRUE)
    )
  log_step("The parts add up to ", round(observed_rise, 2), " points",
           verbose = verbose)
  # small physician counts must not reach the log either
  if ("part" %in% cell_columns && "surgeon_group" %in% cell_columns) {
    log_table(hide_split_counts(sources), "Sources of the rise", verbose)
  }
  sources
}

#' @noRd
hide_split_counts <- function(sources, smallest_shown = 11) {
  # the group totals are public, so one small count hides its whole group
  sources |>
    dplyr::mutate(
      n_physicians = if (any(.data$n_physicians < smallest_shown)) {
        "hidden"
      } else {
        as.character(.data$n_physicians)
      },
      .by = "surgeon_group"
    )
}

#' @noRd
read_split <- function(sources) {
  # parts offset each other, so more than one can be over half of the rise
  main_rows <- sources |>
    dplyr::filter(.data$points > sum(sources$points) / 2, .data$low > 0) |>
    dplyr::arrange(dplyr::desc(.data$points))
  if (sum(sources$points) <= 0 || nrow(main_rows) == 0) {
    return("No single part explains most of the rise")
  }
  paste0("Over half of the rise, largest first: ", paste0(
    main_rows$surgeon_group, " ", stringr::str_to_lower(main_rows$part),
    collapse = "; "
  ))
}

#' @noRd
pick_certification_years <- function(roster_paths, wanted_ids, verbose = TRUE) {
  # the paper's roster decides who is certified; these give only the date
  dated_rosters <- purrr::map(roster_paths, function(roster_path) {
    assertthat::assert_that(file.exists(roster_path),
                            msg = paste("Roster not found:", roster_path))
    year_rows <- build_certification_years(roster_path, verbose)
    if (is.null(year_rows)) return(NULL)
    dplyr::filter(year_rows, .data$subspecialty == "URPS",
                  .data$npi %in% wanted_ids)
  }) |>
    purrr::compact()
  if (length(dated_rosters) == 0) {
    return(tibble::tibble(npi = character(), cert_year = integer()))
  }
  dated_rosters[[which.max(purrr::map_int(dated_rosters, nrow))]] |>
    dplyr::select("npi", "cert_year")
}

#' @noRd
apply_certification_dates <- function(volume_rows, certification_years,
                                      min_pct_dated = 90, verbose = TRUE) {
  check_table(volume_rows, c("Rndrng_NPI", "puf_year", "specialty_group"),
              names(volume_rows), "Volume rows")
  assertthat::assert_that(is.data.frame(certification_years),
                          !anyDuplicated(certification_years$npi))
  board_name <- four_group_specialties[1]
  dated_rows <- volume_rows |>
    dplyr::left_join(certification_years, by = c("Rndrng_NPI" = "npi"),
                     relationship = "many-to-one") |>
    dplyr::mutate(specialty_group = ifelse(
      .data$specialty_group == board_name &
        dplyr::coalesce(.data$puf_year < .data$cert_year, FALSE),
      four_group_specialties[4], .data$specialty_group
    ))
  board_ids <- unique(volume_rows$Rndrng_NPI[
    volume_rows$specialty_group == board_name
  ])
  pct_dated <- 100 * mean(board_ids %in% certification_years$npi)
  date_check <- tibble::tibble(
    n_urogynecologists = length(board_ids), pct_dated = pct_dated,
    can_be_read = pct_dated >= min_pct_dated
  )
  log_table(date_check, "Certification dates", verbose)
  list(volume_rows = dplyr::select(dated_rows, -"cert_year"),
       date_check = date_check)
}
