# COUNTY_PLAN.md: did Medicare Advantage grow more in the counties where
# generalists did slings than where urogynecologists did?

county_reading_words <- c(
  low = paste("Counties differ by less than the gap needed. Where generalists",
              "practice does not explain the rise"),
  high = "Counties alone differ by enough to create the whole rise",
  middle = "The counties can't settle it"
)

# ---- Public files ----

#' @noRd
download_county_files <- function(address_path, county_folder,
                                  verbose = TRUE) {
  addresses <- readr::read_csv(address_path, show_col_types = FALSE)
  check_table(addresses, c("file", "url"), "file", "County file addresses")
  dir.create(county_folder, recursive = TRUE, showWarnings = FALSE)
  purrr::pwalk(addresses, function(file, url) {
    saved_path <- file.path(county_folder,
                            paste0(file, ".", tools::file_ext(url)))
    if (file.exists(saved_path)) {
      log_step("Already there: ", saved_path, verbose = verbose)
      return(invisible(NULL))
    }
    part_path <- paste0(saved_path, ".part")
    utils::download.file(url, part_path, mode = "wb", quiet = TRUE)
    assertthat::assert_that(
      file.size(part_path) > 10000,
      msg = paste("Stop. The download is too small to be whole:", file)
    )
    file.rename(part_path, saved_path)
    log_step("Saved ", saved_path, ", ", file.size(saved_path), " bytes",
             verbose = verbose)
  })
  invisible(county_folder)
}

#' @noRd
as_count <- function(count_text) {
  # hidden counts are "*" or ".", and large ones have commas
  plain_text <- stringr::str_remove_all(count_text, "[,\\s]")
  as.numeric(dplyr::if_else(stringr::str_detect(plain_text, "^\\d+(\\.0)?$"),
                            plain_text, NA_character_))
}

#' @noRd
read_county_plans <- function(zip_path, data_year, verbose = TRUE) {
  assertthat::assert_that(file.exists(zip_path),
                          msg = paste("File not found:", zip_path))
  csv_name <- stringr::str_subset(utils::unzip(zip_path, list = TRUE)$Name,
                                  "(?i)^(?!__MACOSX).*\\.csv$")
  assertthat::assert_that(
    length(csv_name) == 1,
    msg = paste("Need one CSV in the county file for", data_year)
  )
  opened_folder <- tempfile("county_plans")
  csv_path <- utils::unzip(zip_path, files = csv_name, junkpaths = TRUE,
                           exdir = opened_folder)
  all_text <- readr::read_csv(
    csv_path, col_types = readr::cols(.default = readr::col_character()),
    locale = readr::locale(encoding = "latin1"), name_repair = "minimal"
  )
  simple_names <- stringr::str_remove_all(tolower(names(all_text)), "[^a-z]")
  wanted <- c("fips", "eligibles", "enrolled")
  assertthat::assert_that(
    all(wanted %in% simple_names),
    msg = paste0("The county file for ", data_year, " lacks: ",
                 paste(setdiff(wanted, simple_names), collapse = ", "))
  )
  county_rows <- purrr::map(wanted, function(column_name) {
    all_text[[match(column_name, simple_names)]]
  }) |>
    stats::setNames(c("county", "eligible", "enrolled")) |>
    tibble::as_tibble() |>
    dplyr::mutate(
      county = stringr::str_pad(stringr::str_remove(.data$county, "\\.0$"), 5,
                                pad = "0"),
      dplyr::across(c("eligible", "enrolled"), as_count)
    )
  usable <- dplyr::filter(
    county_rows, stringr::str_detect(.data$county, "^\\d{5}$"),
    .data$county != "00000", !is.na(.data$eligible), !is.na(.data$enrolled),
    .data$eligible > 0
  )
  # one county can have several Social Security codes, so its rows are added up
  counties <- usable |>
    dplyr::summarise(dplyr::across(c("eligible", "enrolled"), sum),
                     .by = "county") |>
    dplyr::mutate(plan_pct = 100 * .data$enrolled / .data$eligible) |>
    dplyr::arrange(.data$county)
  # a few small counties list as many people enrolled as eligible, or more, so
  # they have no usable figure and their surgeons get the state's
  is_impossible <- counties$plan_pct >= 100
  assertthat::assert_that(nrow(counties) > 0, sum(is_impossible) <= 10,
                          msg = paste("Unusable county file for", data_year))
  counties <- counties[!is_impossible, ]
  log_step("Counties left out, all or more than all enrolled: ",
           sum(is_impossible), verbose = verbose)
  log_step("County file ", data_year, ": ", nrow(county_rows), " rows, ",
           nrow(counties), " counties, ",
           round(100 * sum(counties$enrolled) / sum(counties$eligible), 1),
           "% in Medicare Advantage", verbose = verbose)
  counties
}

#' @noRd
check_national_share <- function(counties, limits, data_year) {
  national_pct <- 100 * sum(counties$enrolled) / sum(counties$eligible)
  assertthat::assert_that(
    national_pct >= limits[1], national_pct <= limits[2],
    msg = paste0("Stop. The county file for ", data_year, " adds up to ",
                 round(national_pct, 1), "%, outside ", limits[1], "% to ",
                 limits[2], "%.")
  )
  national_pct
}

#' @noRd
read_zip_areas <- function(area_path, verbose = TRUE) {
  assertthat::assert_that(file.exists(area_path),
                          msg = paste("File not found:", area_path))
  area_rows <- readr::read_delim(
    area_path, delim = "|",
    col_types = readr::cols(.default = readr::col_character())
  )
  check_columns <- c("GEOID_ZCTA5_20", "GEOID_COUNTY_20", "AREALAND_PART")
  assertthat::assert_that(all(check_columns %in% names(area_rows)),
                          msg = "The ZIP area file lacks a needed column")
  zip_areas <- area_rows |>
    dplyr::filter(!is.na(.data$GEOID_ZCTA5_20)) |>
    dplyr::mutate(land = as.numeric(.data$AREALAND_PART)) |>
    dplyr::arrange(.data$GEOID_ZCTA5_20, dplyr::desc(.data$land),
                   .data$GEOID_COUNTY_20) |>
    dplyr::distinct(.data$GEOID_ZCTA5_20, .keep_all = TRUE) |>
    dplyr::select("zip" = "GEOID_ZCTA5_20", "county" = "GEOID_COUNTY_20")
  log_step("ZIP code areas: ", nrow(zip_areas), verbose = verbose)
  zip_areas
}

# ---- Surgeons ----

#' @noRd
clean_zip <- function(zip_text) {
  # numbers lose their first zero, and some files hold nine digits
  digits <- stringr::str_remove(stringr::str_trim(zip_text), "\\.0$")
  digits <- dplyr::if_else(stringr::str_detect(digits, "^\\d{3,9}$"), digits,
                           NA_character_)
  dplyr::if_else(
    nchar(digits) > 5,
    stringr::str_sub(stringr::str_pad(digits, 9, pad = "0"), 1, 5),
    stringr::str_pad(digits, 5, pad = "0")
  )
}

#' @noRd
read_surgeon_zips <- function(database_path, data_year,
                              procedure_code = "57288", verbose = TRUE) {
  connection <- open_medicare_database(database_path)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  table_name <- find_year_tables(connection, "service", data_year)$table_name
  field_names <- DBI::dbListFields(connection, table_name)
  zip_column <- stringr::str_subset(field_names, "(?i)(^|_)zip")
  assertthat::assert_that(length(zip_column) == 1,
                          msg = paste("No single ZIP column in", table_name))
  zip_rows <- DBI::dbGetQuery(connection, sprintf(
    paste("SELECT DISTINCT CAST(\"%s\" AS VARCHAR) AS physician_id,",
          "CAST(\"%s\" AS VARCHAR) AS zip FROM \"%s\"",
          "WHERE CAST(\"HCPCS_Cd\" AS VARCHAR) = '%s'"),
    pick_npi_column(connection, table_name), zip_column, table_name,
    procedure_code
  )) |>
    tibble::as_tibble() |>
    dplyr::transmute(
      Rndrng_NPI = stringr::str_remove(.data$physician_id, "\\.0$"),
      zip = clean_zip(.data$zip)
    ) |>
    dplyr::filter(!is.na(.data$zip)) |>
    dplyr::distinct() |>
    dplyr::arrange(.data$Rndrng_NPI, .data$zip)
  surgeon_zips <- dplyr::distinct(zip_rows, .data$Rndrng_NPI,
                                  .keep_all = TRUE)
  log_step("ZIP codes in ", table_name, ": ", nrow(surgeon_zips),
           " providers, ", nrow(zip_rows) - nrow(surgeon_zips),
           " extra ZIP codes dropped", verbose = verbose)
  surgeon_zips
}

#' @noRd
place_zips <- function(zip_codes, zip_areas, first_counties, last_counties,
                       verbose = TRUE) {
  state_share <- function(counties) {
    counties |>
      dplyr::summarise(plan_pct = 100 * sum(.data$enrolled) /
                         sum(.data$eligible),
                       .by = "state")
  }
  add_state <- function(counties) {
    dplyr::mutate(counties, state = stringr::str_sub(.data$county, 1, 2))
  }
  # a county counts only with a figure in both years
  both_years <- dplyr::inner_join(
    dplyr::select(first_counties, "county", "plan_first" = "plan_pct"),
    dplyr::select(last_counties, "county", "plan_last" = "plan_pct"),
    by = "county", relationship = "one-to-one"
  )
  by_state <- dplyr::inner_join(
    dplyr::rename(state_share(add_state(first_counties)),
                  "state_first" = "plan_pct"),
    dplyr::rename(state_share(add_state(last_counties)),
                  "state_last" = "plan_pct"),
    by = "state", relationship = "one-to-one"
  )
  area_plans <- add_state(zip_areas) |>
    dplyr::left_join(both_years, by = "county",
                     relationship = "many-to-one") |>
    dplyr::left_join(by_state, by = "state", relationship = "many-to-one") |>
    dplyr::mutate(
      placed_by = ifelse(is.na(.data$plan_first), "State", "ZIP code area"),
      plan_first = dplyr::coalesce(.data$plan_first, .data$state_first),
      plan_last = dplyr::coalesce(.data$plan_last, .data$state_last)
    ) |>
    dplyr::filter(!is.na(.data$plan_first), !is.na(.data$plan_last))
  prefix_plans <- area_plans |>
    dplyr::mutate(prefix = stringr::str_sub(.data$zip, 1, 3)) |>
    dplyr::summarise(prefix_first = mean(.data$plan_first),
                     prefix_last = mean(.data$plan_last), .by = "prefix")
  placed <- tibble::tibble(zip = zip_codes) |>
    dplyr::mutate(prefix = stringr::str_sub(.data$zip, 1, 3)) |>
    dplyr::left_join(
      dplyr::select(area_plans, "zip", "plan_first", "plan_last", "placed_by"),
      by = "zip", relationship = "many-to-one", na_matches = "never"
    ) |>
    dplyr::left_join(prefix_plans, by = "prefix",
                     relationship = "many-to-one", na_matches = "never") |>
    dplyr::mutate(
      placed_by = dplyr::case_when(
        !is.na(.data$placed_by) ~ .data$placed_by,
        !is.na(.data$prefix_first) ~ "First three digits",
        TRUE ~ "Not placed"
      ),
      plan_first = dplyr::coalesce(.data$plan_first, .data$prefix_first),
      plan_last = dplyr::coalesce(.data$plan_last, .data$prefix_last)
    ) |>
    dplyr::select("zip", "plan_first", "plan_last", "placed_by")
  log_table(
    dplyr::summarise(placed, pct_of_zip_codes = round(100 * dplyr::n() /
                                                        nrow(placed), 1),
                     .by = "placed_by"),
    "How ZIP codes were placed", verbose
  )
  placed
}

# ---- The check ----

#' @noRd
county_loss_share <- function(first_rows, times, overall_kept) {
  # the overall loss stays the same; each county gets its own part of it
  weights <- times * first_rows$n_patients
  scale_to <- overall_kept / stats::weighted.mean(first_rows$kept_county,
                                                  weights)
  thinned_share(first_rows, pmin(1, scale_to * first_rows$kept_county), times)
}

#' @noRd
weighted_median_gap <- function(changes, times, is_listed) {
  repeated_median <- function(chosen) {
    stats::median(rep(changes[chosen], times[chosen]))
  }
  if (sum(times[is_listed]) == 0 || sum(times[!is_listed]) == 0) {
    return(NA_real_)
  }
  repeated_median(!is_listed) - repeated_median(is_listed)
}

#' @noRd
calculate_county_check <- function(first_rows, last_rows, people, plan_share,
                                   overall_kept, first_times, last_times,
                                   people_times) {
  weights <- first_times * first_rows$n_patients
  average_in <- function(values, chosen) {
    stats::weighted.mean(values[chosen], weights[chosen])
  }
  is_uro <- first_rows$is_urogynecologist
  kept_uro <- average_in(first_rows$kept_county, is_uro)
  kept_general <- average_in(first_rows$kept_county, !is_uro)
  change <- first_rows$plan_last - first_rows$plan_first
  group_change <- purrr::map_dbl(four_group_names, function(group_name) {
    average_in(change, first_rows$surgeon_group == group_name)
  })
  share_before <- percent_urogynecologist(first_times * first_rows$n_services,
                                          is_uro)
  observed <- percent_urogynecologist(last_times * last_rows$n_services,
                                      last_rows$is_urogynecologist) -
    share_before
  pct_of_rise <- function(share) 100 * (share - share_before) / observed
  equal <- purrr::map_dbl(overall_kept, function(kept) {
    pct_of_rise(thinned_share(first_rows, rep(kept, nrow(first_rows)),
                              first_times))
  })
  by_county <- purrr::map_dbl(overall_kept, function(kept) {
    pct_of_rise(county_loss_share(first_rows, first_times, kept))
  })
  listed <- purrr::map_dbl(c(FALSE, TRUE), function(uro) {
    in_use <- people$is_urogynecologist == uro
    weighted_median_gap(people$change[in_use], people_times[in_use],
                        people$is_listed[in_use])
  })
  list(
    observed = observed,
    gap = c(implied_plan_share(kept_uro, kept_general, plan_share) -
              plan_share,
            average_in(change, !is_uro) - average_in(change, is_uro)),
    group_change = group_change, equal = equal, by_county = by_county,
    added = by_county - equal, listed = listed
  )
}

#' @noRd
read_county_gap <- function(gap_low, gap_high, needed_gap) {
  dplyr::case_when(
    gap_high < needed_gap[1] ~ county_reading_words[["low"]],
    gap_low > needed_gap[2] ~ county_reading_words[["high"]],
    TRUE ~ county_reading_words[["middle"]]
  )
}

#' Did Medicare Advantage grow more where generalists practice?
#'
#' Compares the growth of Medicare Advantage in the counties where generalists
#' and urogynecologists did slings in `first_year`. The difference is given as
#' a gap in percentage points at `plan_share`, the same scale as the gap that
#' `check_unequal_loss()` finds would be needed for the whole rise. County
#' figures cover everyone with Medicare, not a surgeon's own patients.
#'
#' @param placed_rows Tibble, one row a physician, year and place of service:
#'   `Rndrng_NPI`, `puf_year`, `Place_Of_Srvc`, `specialty_group`,
#'   `n_patients` (11 or more), `n_services`, and for `first_year` also
#'   `plan_first` and `plan_last` (percent of the county in Medicare Advantage
#'   in each year) and `placed_by`, how the county was found.
#' @param losses Tibble with `loss`, a name, and `kept`, the overall proportion
#'   of patients kept (above 0, up to 1).
#' @param plan_share Percent of urogynecologists' patients in Medicare
#'   Advantage in `last_year`, for example 52.
#' @param needed_gap The smallest gap that could create the whole rise (its
#'   lower 95% limit) and its estimate, for example `c(4.6, 8.8)`.
#' @param first_year,last_year The two years compared.
#' @param n_resamples How many times physicians are resampled for intervals.
#' @param seed Random seed, so the intervals can be repeated.
#' @param verbose `TRUE` logs inputs, steps and tables to the console.
#'
#' @return List of five tibbles without counts or places. `county_gap`: the
#'   gap in points with its 95% interval and reading. `county_growth`: for each
#'   group, enrollment in both years and the change. `county_rise`: the
#'   percentage of the rise from equal and from county-based losses.
#'   `still_listed`: median growth for surgeons no longer listed minus those
#'   still listed. `placement`: percent of patients placed each way.
#'
#' @importFrom assertthat assert_that is.count is.number
#' @importFrom dplyr mutate filter select summarise distinct
#' @importFrom purrr map map_dbl
#' @importFrom rlang .data
#' @importFrom stats weighted.mean median quantile
#' @importFrom tibble tibble
#'
#' @examples
#' # 80 surgeons. Enrollment grew to 52% where the urogynecologists are and to
#' # 60% where the urologists are. Half of the urologists are gone by 2023
#' toy_rows <- tibble::tibble(
#'   Rndrng_NPI = as.character(c(1:80, 1:60)),
#'   puf_year = rep(c(2013L, 2023L), c(80, 60)), Place_Of_Srvc = "F",
#'   specialty_group = c(rep("URPS (OB/GYN)", 40), rep("Urology", 40),
#'                       rep("URPS (OB/GYN)", 40), rep("Urology", 20)),
#'   n_patients = c(rep(20:39, 2), rep(11:20, 4), rep(20:39, 2),
#'                  rep(11:20, 2)),
#'   n_services = n_patients,
#'   plan_first = c(rep(30, 80), rep(NA, 60)),
#'   plan_last = c(rep(c(52, 60), each = 40), rep(NA, 60)),
#'   placed_by = c(rep("ZIP code area", 80), rep(NA, 60))
#' )
#'
#' # Example 1: the study's settings, few resamples
#' check_county_plans(
#'   placed_rows = toy_rows,
#'   losses = tibble::tibble(loss = "15%", kept = .85), plan_share = 52,
#'   needed_gap = c(4.6, 8.8), first_year = 2013, last_year = 2023,
#'   n_resamples = 10, seed = 1, verbose = FALSE
#' )$county_gap
#' #> gap_points 8, gap_low 8, gap_high 8: "The counties can't settle it"
#'
#' # Example 2: a smaller gap would be enough
#' check_county_plans(
#'   placed_rows = toy_rows,
#'   losses = tibble::tibble(loss = "15%", kept = .85), plan_share = 52,
#'   needed_gap = c(2, 5), first_year = 2013, last_year = 2023,
#'   n_resamples = 10, seed = 1, verbose = FALSE
#' )$county_gap$reading
#' #> "Counties alone differ by enough to create the whole rise"
#'
#' # Example 3: two losses, with the log in the console
#' check_county_plans(
#'   placed_rows = toy_rows,
#'   losses = tibble::tibble(loss = c("5%", "20%"), kept = c(.95, .8)),
#'   plan_share = 52, needed_gap = c(4.6, 8.8), first_year = 2013,
#'   last_year = 2023, n_resamples = 10, seed = 57288, verbose = TRUE
#' )$county_rise
#' #> one row a loss: percent of the rise with equal and county-based losses
#' @export
check_county_plans <- function(placed_rows, losses, plan_share = 52,
                               needed_gap = c(4.6, 8.8), first_year = 2013,
                               last_year = 2023, n_resamples = 1000,
                               seed = 57288, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    is.data.frame(placed_rows), is.data.frame(losses),
    assertthat::is.number(plan_share), plan_share > 0, plan_share < 100,
    is.numeric(needed_gap), length(needed_gap) == 2, !is.unsorted(needed_gap),
    assertthat::is.number(first_year), assertthat::is.number(last_year),
    first_year < last_year, assertthat::is.count(n_resamples),
    assertthat::is.number(seed)
  )
  check_table(placed_rows, c("Rndrng_NPI", "puf_year", "Place_Of_Srvc",
                             "specialty_group", "n_patients", "n_services"),
              c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"), "Placed rows")
  assertthat::assert_that(
    all(c("plan_first", "plan_last", "placed_by") %in% names(placed_rows)),
    msg = "Placed rows need plan_first, plan_last and placed_by"
  )
  check_table(losses, c("loss", "kept"), "loss", "Losses")
  log_step("Inputs: ", nrow(placed_rows), " rows, ", first_year, " and ",
           last_year, ", needed gap ", needed_gap[2], " points (from ",
           needed_gap[1], "), ", n_resamples, " resamples, seed ", seed,
           verbose = verbose)

  both_years <- placed_rows |>
    add_surgeon_group() |>
    dplyr::filter(.data$puf_year %in% c(first_year, last_year))
  first_all <- dplyr::filter(both_years, .data$puf_year == first_year)
  placement <- first_all |>
    dplyr::mutate(surgeons = ifelse(.data$is_urogynecologist,
                                    "Urogynecologists", "Generalists")) |>
    dplyr::summarise(patients = sum(.data$n_patients),
                     .by = c("surgeons", "placed_by")) |>
    dplyr::mutate(pct_of_patients = round(100 * .data$patients /
                                            sum(.data$patients), 1),
                  .by = "surgeons") |>
    dplyr::select(-"patients") |>
    dplyr::arrange(.data$surgeons, dplyr::desc(.data$pct_of_patients))
  log_table(placement, "How surgeons' counties were found", verbose)
  not_placed <- placement$pct_of_patients[placement$placed_by == "Not placed"]
  assertthat::assert_that(
    !any(not_placed > 5),
    msg = "Stop. Over 5% of one group's patients are without a county."
  )
  # the share seen in 2023 needs no county, so only 2013 rows are dropped
  both_years <- both_years |>
    dplyr::filter(.data$puf_year == last_year | !is.na(.data$plan_first)) |>
    dplyr::mutate(kept_county = (100 - .data$plan_last) /
                    (100 - .data$plan_first))
  in_first <- both_years$puf_year == first_year
  first_rows <- both_years[in_first, ]
  last_rows <- both_years[!in_first, ]
  assertthat::assert_that(
    nrow(first_rows) > 0, nrow(last_rows) > 0,
    any(first_rows$is_urogynecologist), any(!first_rows$is_urogynecologist),
    all(is.finite(first_rows$kept_county)),
    msg = "Both years and both kinds of surgeon need rows with a county"
  )
  people <- first_rows |>
    dplyr::mutate(change = .data$plan_last - .data$plan_first,
                  is_listed = .data$Rndrng_NPI %in% last_rows$Rndrng_NPI) |>
    dplyr::distinct(.data$Rndrng_NPI, .keep_all = TRUE)
  people_positions <- match(people$Rndrng_NPI, both_years$Rndrng_NPI)
  calculate_with <- function(times) {
    calculate_county_check(first_rows, last_rows, people, plan_share,
                           losses$kept, times[in_first], times[!in_first],
                           times[people_positions])
  }
  as_seen <- calculate_with(rep(1, nrow(both_years)))
  resampled <- resample_people(both_years$Rndrng_NPI, n_resamples, seed) |>
    purrr::map(calculate_with)
  log_step("Finished ", n_resamples, " resamples", verbose = verbose)
  limits_of <- function(element, side) {
    purrr::map_dbl(find_limits(resampled, element), side)
  }

  county_gap <- tibble::tibble(
    gap_points = as_seen$gap[1], gap_low = limits_of("gap", 1)[1],
    gap_high = limits_of("gap", 2)[1], needed_lowest = needed_gap[1],
    needed_estimate = needed_gap[2], change_difference = as_seen$gap[2],
    change_difference_low = limits_of("gap", 1)[2],
    change_difference_high = limits_of("gap", 2)[2]
  ) |>
    dplyr::mutate(reading = read_county_gap(.data$gap_low, .data$gap_high,
                                            needed_gap))
  county_growth <- first_rows |>
    dplyr::mutate(change = .data$plan_last - .data$plan_first) |>
    dplyr::summarise(
      pct_first = stats::weighted.mean(.data$plan_first, .data$n_patients),
      pct_last = stats::weighted.mean(.data$plan_last, .data$n_patients),
      change_median = stats::median(.data$change),
      change_quartile_1 = stats::quantile(.data$change, .25, names = FALSE),
      change_quartile_3 = stats::quantile(.data$change, .75, names = FALSE),
      .by = "surgeon_group"
    ) |>
    dplyr::left_join(tibble::tibble(
      surgeon_group = four_group_names, change_average = as_seen$group_change,
      change_low = limits_of("group_change", 1),
      change_high = limits_of("group_change", 2)
    ), by = "surgeon_group", relationship = "one-to-one") |>
    dplyr::arrange(match(.data$surgeon_group, four_group_names))
  county_rise <- tibble::tibble(
    loss = losses$loss, observed_rise = as_seen$observed,
    pct_equal_loss = as_seen$equal, pct_county_loss = as_seen$by_county,
    pct_county_low = limits_of("by_county", 1),
    pct_county_high = limits_of("by_county", 2), added_pct = as_seen$added,
    added_low = limits_of("added", 1), added_high = limits_of("added", 2)
  )
  still_listed <- tibble::tibble(
    surgeons = c("Generalists", "Urogynecologists"),
    difference = as_seen$listed, difference_low = limits_of("listed", 1),
    difference_high = limits_of("listed", 2)
  )
  log_table(county_gap, "Gap from counties, beside the gap needed", verbose)
  log_table(county_growth, "Medicare Advantage where each group practiced",
            verbose)
  log_table(county_rise, "Percent of the rise, equal and county-based losses",
            verbose)
  log_table(still_listed, "Growth: no longer listed minus still listed",
            verbose)
  list(county_gap = county_gap, county_growth = county_growth,
       county_rise = county_rise, still_listed = still_listed,
       placement = placement)
}

# ---- Grid of unequal losses ----

#' @noRd
calculate_loss_grid <- function(patient_rows, first_year, last_year,
                                losses_pct = seq(0, 70, 5), verbose = TRUE) {
  assertthat::assert_that(all(losses_pct >= 0 & losses_pct < 100))
  grouped_rows <- add_surgeon_group(patient_rows)
  first_rows <- dplyr::filter(grouped_rows, .data$puf_year == first_year)
  last_rows <- dplyr::filter(grouped_rows, .data$puf_year == last_year)
  share_before <- percent_urogynecologist(first_rows$n_services,
                                          first_rows$is_urogynecologist)
  observed_rise <- percent_urogynecologist(last_rows$n_services,
                                           last_rows$is_urogynecologist) -
    share_before
  loss_grid <- tidyr::expand_grid(urogynecologist_loss_pct = losses_pct,
                                  generalist_loss_pct = losses_pct) |>
    dplyr::mutate(
      predicted_rise = purrr::map2_dbl(
        .data$urogynecologist_loss_pct, .data$generalist_loss_pct,
        function(uro_loss, general_loss) {
          kept_each <- ifelse(first_rows$is_urogynecologist,
                              1 - uro_loss / 100, 1 - general_loss / 100)
          thinned_share(first_rows, kept_each) - share_before
        }
      ),
      pct_of_rise = 100 * .data$predicted_rise / observed_rise
    )
  log_step("Grid of unequal losses: ", nrow(loss_grid), " pairs",
           verbose = verbose)
  loss_grid
}

# ---- From files to tables ----

#' @noRd
check_county_guards <- function(county_rise, known_rise, known_equal_pct) {
  assertthat::assert_that(
    round(county_rise$observed_rise[1], 1) == known_rise,
    msg = "Stop. The rise is not the one already reported."
  )
  assertthat::assert_that(
    isTRUE(all.equal(round(county_rise$pct_equal_loss, 1), known_equal_pct)),
    msg = paste0("Stop. Equal losses give ",
                 paste(round(county_rise$pct_equal_loss, 1),
                       collapse = "% and "),
                 "%, not the percentages already in the paper.")
  )
  TRUE
}

#' @noRd
run_county_plans <- function(input_paths, county_folder,
                             step = c("download", "check", "trial", "full"),
                             address_path = "inputs/county_file_addresses.csv",
                             ascertainment_path =
                               "tables/table_s1_ascertainment_by_year.csv",
                             known_totals = c(1507, 139296), known_rise = 16.4,
                             known_equal_pct = c(37.6, 16.8),
                             national_limits = list(c(25, 33), c(45, 56)),
                             n_resamples = 1000, seed = 57288,
                             verbose = TRUE) {
  step <- match.arg(step)
  log_step("Inputs: step ", step, ", county files ", county_folder,
           ", database ", input_paths$medicare_database, verbose = verbose)
  if (step == "download") {
    return(invisible(download_county_files(address_path, county_folder,
                                           verbose)))
  }
  first_counties <- read_county_plans(
    file.path(county_folder, "plans_2013.zip"), 2013, verbose
  )
  last_counties <- read_county_plans(
    file.path(county_folder, "plans_2023.zip"), 2023, verbose
  )
  check_national_share(first_counties, national_limits[[1]], 2013)
  check_national_share(last_counties, national_limits[[2]], 2023)
  zip_areas <- read_zip_areas(file.path(county_folder, "zip_areas.txt"),
                              verbose)
  surgeon_zips <- read_surgeon_zips(input_paths$medicare_database, 2013,
                                    "57288", verbose)
  if (step == "check") {
    log_step("Finished the check step: every file can be read",
             verbose = verbose)
    return(invisible(NULL))
  }
  patient_rows <- load_patient_rows(input_paths, known_totals, verbose)
  if (step == "trial") {
    set.seed(seed)
    few_people <- sample(unique(patient_rows$Rndrng_NPI),
                         min(200, dplyr::n_distinct(patient_rows$Rndrng_NPI)))
    patient_rows <- dplyr::filter(patient_rows,
                                  .data$Rndrng_NPI %in% few_people)
    n_resamples <- min(50, n_resamples)
  }
  zip_plans <- place_zips(unique(surgeon_zips$zip), zip_areas, first_counties,
                          last_counties, verbose)
  surgeon_plans <- surgeon_zips |>
    dplyr::left_join(zip_plans, by = "zip", relationship = "many-to-one") |>
    dplyr::mutate(puf_year = 2013) |>
    dplyr::select(-"zip")
  placed_rows <- patient_rows |>
    dplyr::mutate(puf_year = as.numeric(.data$puf_year)) |>
    dplyr::left_join(surgeon_plans, by = c("Rndrng_NPI", "puf_year"),
                     relationship = "many-to-one") |>
    dplyr::mutate(placed_by = dplyr::coalesce(.data$placed_by, "Not placed"))
  losses <- read_national_losses(ascertainment_path, 2013, 2023, verbose)
  check_tables <- check_county_plans(placed_rows, losses, 52, c(4.6, 8.8),
                                     2013, 2023, n_resamples, seed, verbose)
  if (step == "full") {
    any_dropped <- any(check_tables$placement$placed_by == "Not placed")
    if (any_dropped) {
      # with someone left out, the paper's numbers come from everyone
      everyone <- check_cut_off(patient_rows, losses, 2013, 2023, 2, seed,
                                FALSE)$rise |>
        dplyr::filter(.data$approach == cut_off_approaches[1])
      check_county_guards(
        dplyr::rename(everyone, "pct_equal_loss" = "pct_of_rise"),
        known_rise, known_equal_pct
      )
    } else {
      check_county_guards(check_tables$county_rise, known_rise,
                          known_equal_pct)
    }
    log_step("The paper's rise and equal-loss percentages came back",
             verbose = verbose)
  }
  check_tables$loss_grid <- calculate_loss_grid(patient_rows, 2013, 2023,
                                                seq(0, 70, 5), verbose)
  tables_folder <- file.path(input_paths$tables_folder, "county_plans",
                             if (step == "trial") "trial" else "")
  purrr::iwalk(check_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the ", step, " step", verbose = verbose)
  invisible(check_tables)
}
