# 2010 to 2012, as planned in EARLIER_YEARS_PLAN.md. Part 1 counts slings by
# Medicare specialty from 2010, without physicians. Part 2 adds the 2012
# surgeon file. The main analysis stays 2013 to 2023.

specialty_file_columns <- c(
  "HCPCS_CD", "HCPCS_INITIAL_MODIFIER_CD", "PROVIDER_SPEC_CD",
  "TYPE_OF_SERVICE_CD", "HCPCS_SECOND_MODIFIER_CD", "SUBMITTED_SERVICE_CNT"
)
assistant_modifiers <- c("80", "81", "82", "AS")
hidden_row_values <- c(1, 5, 10)
old_surgeon_columns <- c(
  Rndrng_NPI = "npi", Rndrng_Prvdr_Ent_Cd = "nppes_entity_code",
  Rndrng_Prvdr_Type = "provider_type",
  Rndrng_Prvdr_State_Abrvtn = "nppes_provider_state",
  HCPCS_Cd = "hcpcs_code", Place_Of_Srvc = "place_of_service",
  Tot_Benes = "bene_unique_cnt", Tot_Srvcs = "line_srvc_cnt",
  Avg_Mdcr_Alowd_Amt = "average_medicare_allowed_amt"
)

# ---- Part 1: slings by specialty ----

#' @noRd
read_size_line <- function(header_lines) {
  # the last size belongs to the file itself, after any redirect
  sizes <- stringr::str_match(
    header_lines, stringr::regex("^content-length:\\s*(\\d+)",
                                 ignore_case = TRUE)
  )[, 2]
  sizes <- as.numeric(sizes[!is.na(sizes)])
  if (length(sizes) == 0) NA_real_ else sizes[length(sizes)]
}

#' @noRd
ask_file_size <- function(file_url) read_size_line(curlGetHeaders(file_url))

#' @noRd
ask_free_space <- function(folder) {
  # df prints one line a drive; the fourth number is free space in KB
  drive_lines <- system2("df", c("-Pk", shQuote(normalizePath(folder))),
                         stdout = TRUE)
  drive_numbers <- stringr::str_match(
    drive_lines[length(drive_lines)], "\\s(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+\\d+%"
  )
  free_space <- 1024 * as.numeric(drive_numbers[, 4])
  assertthat::assert_that(!is.na(free_space),
                          msg = "Stop. Free space could not be read.")
  free_space
}

#' @noRd
stop_on_full_drive <- function(expected_size, free_space, keep_free,
                               data_year) {
  size_needed <- dplyr::coalesce(expected_size, 1e10)
  assertthat::assert_that(
    free_space - size_needed >= keep_free,
    msg = paste0("Stop. Not enough room for the ", data_year, " file: ",
                 round(free_space / 1e9, 1), " GB free, ",
                 round(size_needed / 1e9, 1), " GB needed, and ",
                 round(keep_free / 1e9), " GB has to stay free.")
  )
}

#' @noRd
name_year_extract <- function(input_paths, data_year,
                              extract_folder = "specialty_slings") {
  file.path(input_paths$work_folder, extract_folder, paste0(data_year, ".rds"))
}

#' @noRd
save_year_extract <- function(raw_path, input_paths, data_year,
                              verbose = TRUE,
                              extract_folder = "specialty_slings",
                              extra_columns = character(0)) {
  extract_path <- name_year_extract(input_paths, data_year, extract_folder)
  sling_cells <- read_specialty_file(raw_path, data_year, "57288", verbose,
                                     extra_columns)
  dir.create(dirname(extract_path), recursive = TRUE, showWarnings = FALSE)
  saveRDS(sling_cells, extract_path)
  log_step(data_year, ": kept ", nrow(sling_cells), " sling rows in ",
           extract_path, verbose = verbose)
  invisible(sling_cells)
}

#' @noRd
list_specialty_files <- function(raw_folder, data_year) {
  list.files(raw_folder, full.names = TRUE, pattern = paste0(
    "^(PSPS|Physician_Supplier_Procedure_Summary)_", data_year, ".*\\.csv$"
  ))
}

#' @noRd
download_specialty_slings <- function(specialty_files, input_paths,
                                      size_reader = ask_file_size,
                                      space_reader = ask_free_space,
                                      keep_free = 20e9, verbose = TRUE,
                                      extract_folder = "specialty_slings",
                                      extra_columns = character(0)) {
  # one file at a time: download, keep the sling rows, remove the download.
  # Only a file that this function fetched itself is ever removed
  raw_folder <- input_paths$raw_folder
  dir.create(raw_folder, recursive = TRUE, showWarnings = FALSE)
  previous_timeout <- options(timeout = 7200)
  on.exit(options(previous_timeout), add = TRUE)
  purrr::pwalk(specialty_files, function(year, url, ...) {
    if (file.exists(name_year_extract(input_paths, year, extract_folder)) ||
        length(list_specialty_files(raw_folder, year)) > 0) {
      log_step(year, ": already there, nothing fetched", verbose = verbose)
      return(invisible(NULL))
    }
    expected_size <- size_reader(url)
    stop_on_full_drive(expected_size, space_reader(raw_folder), keep_free,
                       year)
    fetched_path <- file.path(raw_folder,
                              paste0("being_fetched_", year, ".part"))
    on.exit(unlink(fetched_path), add = TRUE)
    utils::download.file(url, fetched_path, mode = "wb", quiet = TRUE)
    found_size <- file.size(fetched_path)
    assertthat::assert_that(
      is.na(expected_size) || found_size == expected_size,
      msg = paste0("Stop. The ", year, " download is not whole: ", found_size,
                   " of ", expected_size, " bytes.")
    )
    log_step(year, ": fetched ", round(found_size / 1e6), " MB, whole: ",
             if (is.na(expected_size)) "size not given" else "yes",
             verbose = verbose)
    save_year_extract(fetched_path, input_paths, year, verbose,
                      extract_folder, extra_columns)
  })
  invisible(raw_folder)
}

#' @noRd
clean_column_names <- function(column_names) {
  column_names |>
    stringr::str_remove_all("[\"\\uFEFF]") |>
    stringr::str_squish()
}

#' @noRd
parse_shown_count <- function(count_text) {
  # blank or * means hidden, which is Medicare's rule for counts under 11
  count_text <- stringr::str_squish(dplyr::coalesce(count_text, ""))
  is_hidden <- count_text %in% c("", "*", ".", "NA")
  shown_count <- suppressWarnings(
    as.numeric(stringr::str_remove_all(count_text, ","))
  )
  assertthat::assert_that(
    !any(is.na(shown_count) & !is_hidden),
    msg = "Stop. A sling count is not a number."
  )
  shown_count
}

#' @noRd
read_specialty_file <- function(file_path, data_year,
                                procedure_code = "57288", verbose = TRUE,
                                extra_columns = character(0)) {
  assertthat::assert_that(file.exists(file_path))
  kept_columns <- c(specialty_file_columns, extra_columns)
  keep_slings <- function(piece, position) {
    names(piece) <- clean_column_names(names(piece)) |>
      toupper() |>
      stringr::str_remove("^PSPS_")
    absent_columns <- setdiff(kept_columns, names(piece))
    assertthat::assert_that(
      length(absent_columns) == 0,
      msg = paste(data_year, "specialty file lacks:",
                  paste(absent_columns, collapse = ", "))
    )
    piece |>
      dplyr::filter(.data$HCPCS_CD == procedure_code) |>
      dplyr::select(dplyr::all_of(kept_columns))
  }
  sling_cells <- readr::read_csv_chunked(
    file_path, callback = readr::DataFrameCallback$new(keep_slings),
    chunk_size = 250000, progress = FALSE, na = "",
    col_types = readr::cols(.default = readr::col_character())
  )
  assertthat::assert_that(
    !is.null(sling_cells), nrow(sling_cells) > 0,
    msg = paste("Stop. The", data_year, "specialty file has no sling rows.")
  )
  sling_cells <- sling_cells |>
    dplyr::mutate(
      year = as.integer(data_year),
      PROVIDER_SPEC_CD = stringr::str_pad(.data$PROVIDER_SPEC_CD, 2, "left",
                                          "0"),
      n_services = parse_shown_count(.data$SUBMITTED_SERVICE_CNT)
    )
  assertthat::assert_that(
    !any(sling_cells$n_services > 0 & sling_cells$n_services < 11,
         na.rm = TRUE),
    msg = paste("Stop. The", data_year, "file shows counts under 11, so it is",
                "the restricted version, not the public one.")
  )
  log_step(data_year, " specialty file: ", nrow(sling_cells), " sling rows, ",
           sum(is.na(sling_cells$n_services)), " with a hidden count",
           verbose = verbose)
  sling_cells
}

#' @noRd
find_specialty_file <- function(raw_folder, data_year) {
  matching_files <- list_specialty_files(raw_folder, data_year)
  assertthat::assert_that(
    length(matching_files) == 1,
    msg = paste0("Need one ", data_year, " specialty file in ", raw_folder,
                 ", found ", length(matching_files), ".")
  )
  matching_files
}

#' @noRd
count_specialty_year <- function(sling_cells) {
  # surgeons' own rows only: type 2 is surgery, 8 is an assistant, F a facility
  sling_cells |>
    dplyr::filter(
      .data$TYPE_OF_SERVICE_CD == "2",
      !dplyr::coalesce(.data$HCPCS_INITIAL_MODIFIER_CD, "") %in%
        assistant_modifiers,
      !dplyr::coalesce(.data$HCPCS_SECOND_MODIFIER_CD, "") %in%
        assistant_modifiers
    ) |>
    dplyr::mutate(specialty = dplyr::case_match(
      .data$PROVIDER_SPEC_CD, "34" ~ "Urology", c("16", "98") ~ "OB/GYN",
      .default = "Other"
    )) |>
    dplyr::summarise(
      n_shown = sum(.data$n_services, na.rm = TRUE),
      n_hidden_rows = sum(is.na(.data$n_services)),
      .by = c("year", "specialty")
    ) |>
    dplyr::arrange(.data$year, .data$specialty)
}

#' @noRd
check_specialty_totals <- function(sling_cells, national_totals,
                                   verbose = TRUE) {
  # every row, facility fees and assistants included, against Medicare's total.
  # Submitted services can't be fewer than the allowed ones Medicare counts
  total_check <- sling_cells |>
    dplyr::summarise(
      n_shown = sum(.data$n_services, na.rm = TRUE),
      n_hidden_rows = sum(is.na(.data$n_services)), .by = "year"
    ) |>
    dplyr::mutate(
      highest_possible = .data$n_shown + 10 * .data$n_hidden_rows
    ) |>
    dplyr::left_join(
      dplyr::select(national_totals, "year", "national_services"),
      by = "year", relationship = "one-to-one"
    ) |>
    dplyr::arrange(.data$year)
  log_table(total_check, "Specialty files against Medicare's national totals",
            verbose)
  short_years <- dplyr::filter(total_check, .data$n_hidden_rows > 0,
                               .data$highest_possible <
                                 .data$national_services)
  assertthat::assert_that(
    nrow(short_years) == 0,
    msg = paste("Stop. A specialty file is too small to be whole:",
                paste(short_years$year, collapse = ", "))
  )
  total_check
}

#' Calculate urology's proportion of slings when small counts are hidden
#'
#' Medicare's public specialty file hides every count under 11. The proportion
#' of slings by urologists, among urologists and OB/GYNs together, is worked
#' out with each hidden row counted as 1, 5 or 10 slings. The lowest and highest
#' proportions possible in each year are added.
#'
#' @param specialty_counts Tibble with `year`, `specialty` ("Urology" and
#'   "OB/GYN"; others are ignored), `n_shown` and `n_hidden_rows`.
#' @param hidden_values Numbers from 1 to 10 to use for a hidden row.
#' @param verbose `TRUE` logs the inputs and the table to the console.
#'
#' @return Tibble, one row a year and hidden value: `year`, `hidden_as`,
#'   `urology_services`, `obgyn_services`, `urology_pct`, `lowest_pct` and
#'   `highest_pct`.
#'
#' @importFrom assertthat assert_that
#' @importFrom dplyr filter mutate select arrange transmute
#' @importFrom tidyr pivot_wider expand_grid
#'
#' @examples
#' toy_counts <- tibble::tribble(
#'   ~year, ~specialty, ~n_shown, ~n_hidden_rows,
#'   2010, "Urology", 600, 10,
#'   2010, "OB/GYN",  400, 10
#' )
#' # Example 1: hidden rows as 1, 5 and 10
#' calculate_urology_share(toy_counts, hidden_values = c(1, 5, 10),
#'                         verbose = FALSE)$urology_pct
#' #> [1] 59.80392 59.09091 58.33333
#'
#' # Example 2: one value, with the limits
#' calculate_urology_share(toy_counts, hidden_values = 5,
#'                         verbose = FALSE)[, c("lowest_pct", "highest_pct")]
#' #> lowest_pct 54.95495, highest_pct 63.06306
#'
#' # Example 3: nothing is hidden, so all versions agree
#' calculate_urology_share(dplyr::mutate(toy_counts, n_hidden_rows = 0),
#'                         hidden_values = c(1, 10), verbose = TRUE)
#' @export
calculate_urology_share <- function(specialty_counts,
                                    hidden_values = hidden_row_values,
                                    verbose = FALSE) {
  check_verbose(verbose)
  check_table(specialty_counts,
              c("year", "specialty", "n_shown", "n_hidden_rows"),
              c("year", "specialty"), "Specialty counts")
  assertthat::assert_that(is.numeric(hidden_values),
                          all(hidden_values >= 1 & hidden_values <= 10))
  log_step("Inputs: ", nrow(specialty_counts), " rows, hidden rows as ",
           paste(hidden_values, collapse = ", "), verbose = verbose)
  share_rows <- specialty_counts |>
    dplyr::filter(.data$specialty %in% c("Urology", "OB/GYN")) |>
    dplyr::mutate(specialty = ifelse(.data$specialty == "Urology", "urology",
                                     "obgyn")) |>
    tidyr::pivot_wider(names_from = "specialty",
                       values_from = c("n_shown", "n_hidden_rows")) |>
    tidyr::expand_grid(hidden_as = hidden_values) |>
    dplyr::mutate(
      urology_services = .data$n_shown_urology +
        .data$hidden_as * .data$n_hidden_rows_urology,
      obgyn_services = .data$n_shown_obgyn +
        .data$hidden_as * .data$n_hidden_rows_obgyn,
      urology_pct = 100 * .data$urology_services /
        (.data$urology_services + .data$obgyn_services),
      urology_least = .data$n_shown_urology + .data$n_hidden_rows_urology,
      urology_most = .data$n_shown_urology + 10 * .data$n_hidden_rows_urology,
      obgyn_least = .data$n_shown_obgyn + .data$n_hidden_rows_obgyn,
      obgyn_most = .data$n_shown_obgyn + 10 * .data$n_hidden_rows_obgyn,
      lowest_pct = 100 * .data$urology_least /
        (.data$urology_least + .data$obgyn_most),
      highest_pct = 100 * .data$urology_most /
        (.data$urology_most + .data$obgyn_least)
    ) |>
    dplyr::select("year", "hidden_as", "urology_services", "obgyn_services",
                  "urology_pct", "lowest_pct", "highest_pct") |>
    dplyr::arrange(.data$year, .data$hidden_as)
  log_table(share_rows, "Urology's proportion of slings", verbose)
  share_rows
}

#' @noRd
read_specialty_trend <- function(urology_shares, has_hidden_rows) {
  # the rule is in the plan: at least half as fast, or under a quarter
  absent_years <- setdiff(c(2010, 2012, 2015), urology_shares$year)
  assertthat::assert_that(
    length(absent_years) == 0,
    msg = paste("Stop. A year is missing:",
                paste(absent_years, collapse = ", "))
  )
  falls <- urology_shares |>
    dplyr::summarise(
      yearly_fall_before = (.data$urology_pct[.data$year == 2010] -
                              .data$urology_pct[.data$year == 2012]) / 2,
      yearly_fall_after = (.data$urology_pct[.data$year == 2012] -
                             .data$urology_pct[.data$year == 2015]) / 3,
      .by = "hidden_as"
    ) |>
    dplyr::mutate(before_as_part_of_after = round(
      .data$yearly_fall_before / .data$yearly_fall_after, 6
    ))
  comparable <- has_hidden_rows && all(falls$yearly_fall_after >= 0.5)
  falls |>
    dplyr::mutate(reading = dplyr::case_when(
      !comparable ~ "These data can't tell when the shift began",
      all(.data$before_as_part_of_after >= 0.5) ~ paste(
        "The shift away from urologists was already under way before",
        "certification"
      ),
      all(.data$before_as_part_of_after < 0.25) ~
        "The shift away from urologists came mainly after 2012",
      TRUE ~ "These data can't tell when the shift began"
    ))
}

# ---- Part 2: 2012 by surgeon ----

#' @noRd
translate_specialty_names <- function(provider_type) {
  dplyr::case_match(
    provider_type, "Obstetrics/Gynecology" ~ "Obstetrics & Gynecology",
    "Gynecological/Oncology" ~ "Gynecological Oncology",
    .default = provider_type
  )
}

#' @noRd
stop_on_short_file <- function(n_rows, least_rows) {
  assertthat::assert_that(
    n_rows >= least_rows,
    msg = paste("Stop. The 2012 surgeon file has", n_rows,
                "rows, but Medicare says over 9 million.")
  )
}

#' @noRd
read_old_surgeon_file <- function(file_path, data_year = 2012,
                                  least_rows = 9e6, verbose = TRUE) {
  assertthat::assert_that(file.exists(file_path))
  n_rows <- 0
  keep_slings <- function(piece, position) {
    n_rows <<- n_rows + nrow(piece)
    names(piece) <- tolower(clean_column_names(names(piece)))
    absent_columns <- setdiff(old_surgeon_columns, names(piece))
    assertthat::assert_that(
      length(absent_columns) == 0,
      msg = paste("The 2012 surgeon file lacks:",
                  paste(absent_columns, collapse = ", "))
    )
    piece |>
      dplyr::select(dplyr::all_of(old_surgeon_columns)) |>
      dplyr::mutate(dplyr::across(dplyr::everything(), \(column) {
        stringr::str_squish(stringr::str_remove_all(column, "\""))
      })) |>
      dplyr::filter(.data$HCPCS_Cd == "57288")
  }
  # quotes are read as plain letters, because a stray one would swallow rows
  sling_rows <- readr::read_delim_chunked(
    file_path, callback = readr::DataFrameCallback$new(keep_slings),
    delim = "\t", quote = "", chunk_size = 250000, progress = FALSE,
    col_types = readr::cols(.default = readr::col_character())
  )
  stop_on_short_file(n_rows, least_rows)
  log_step(data_year, " surgeon file: ", n_rows, " rows, ", nrow(sling_rows),
           " with slings", verbose = verbose)
  finish_old_rows(sling_rows, data_year)
}

#' @noRd
finish_old_rows <- function(sling_rows, data_year) {
  sling_rows <- sling_rows |>
    dplyr::mutate(
      dplyr::across(c("Tot_Benes", "Tot_Srvcs", "Avg_Mdcr_Alowd_Amt"),
                    as.numeric),
      Rndrng_Prvdr_Type = translate_specialty_names(.data$Rndrng_Prvdr_Type),
      puf_year = as.integer(data_year)
    ) |>
    dplyr::select(dplyr::all_of(c(puf_columns, "puf_year")))
  check_table(sling_rows,
              c("Rndrng_NPI", "puf_year", "Tot_Srvcs", "Tot_Benes",
                "Rndrng_Prvdr_Type"),
              c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"), "2012 slings")
  assertthat::assert_that(
    all(sling_rows$Tot_Benes >= 11),
    msg = "Stop. The 2012 file has a sling row with under 11 patients."
  )
  sling_rows
}

#' @noRd
load_old_surgeon_rows <- function(input_paths, least_rows, verbose = TRUE) {
  # a file in the raw folder first, then the Medicare database, else NULL
  old_files <- list.files(
    input_paths$raw_folder, full.names = TRUE,
    pattern = "^Medicare_Provider_Util_Payment_PUF_CY2012.*\\.(txt|TXT)$"
  )
  if (length(old_files) == 1) {
    return(read_old_surgeon_file(old_files, 2012, least_rows, verbose))
  }
  if (file.exists(input_paths$medicare_database)) {
    connection <- open_medicare_database(input_paths$medicare_database)
    on.exit(DBI::dbDisconnect(connection), add = TRUE)
    old_table <- "medicare_part_b_by_service_2012"
    if (old_table %in% DBI::dbListTables(connection)) {
      stop_on_short_file(as.numeric(DBI::dbGetQuery(connection, sprintf(
        "SELECT COUNT(*) AS n_rows FROM \"%s\"", old_table
      ))$n_rows), least_rows)
      return(finish_old_rows(
        extract_sling_rows(connection, 2012, "57288", verbose), 2012
      ))
    }
  }
  log_step("No 2012 surgeon file in ", input_paths$raw_folder,
           " or the database, so part 2 is left out", verbose = verbose)
  NULL
}

#' @noRd
build_early_volume <- function(old_rows, input_paths, known_totals,
                               verbose = TRUE) {
  later_rows <- read_cached_rows(input_paths$cache, verbose) |>
    dplyr::filter(.data$puf_year %in% 2013:2023)
  volume_rows <- classify_cohort(
    load_study_code(input_paths$repo),
    dplyr::bind_rows(old_rows, later_rows), input_paths
  )$provider_volume |>
    dplyr::rename(n_services = "annual_sling_count") |>
    dplyr::select("Rndrng_NPI", "puf_year", "specialty_group", "n_services")
  paper_rows <- dplyr::filter(volume_rows, .data$puf_year >= 2013)
  found_totals <- c(dplyr::n_distinct(paper_rows$Rndrng_NPI),
                    sum(paper_rows$n_services))
  assertthat::assert_that(
    all(found_totals == known_totals),
    msg = paste0("Stop. With 2012 added, 2013 to 2023 has ", found_totals[1],
                 " physicians and ", found_totals[2], " services, not the ",
                 known_totals[1], " and ", known_totals[2],
                 " already reported.")
  )
  log_step("Cohort with 2012: ", nrow(volume_rows), " physician-years; 2013 ",
           "to 2023 is unchanged", verbose = verbose)
  volume_rows
}

#' @noRd
summarise_early_groups <- function(volume_rows) {
  volume_rows |>
    add_surgeon_group() |>
    dplyr::summarise(
      n_physicians = dplyr::n_distinct(.data$Rndrng_NPI),
      n_services = sum(.data$n_services),
      .by = c("puf_year", "surgeon_group")
    ) |>
    dplyr::mutate(
      pct_of_services = 100 * .data$n_services / sum(.data$n_services),
      .by = "puf_year"
    ) |>
    dplyr::mutate(n_physicians = ifelse(.data$n_physicians < 11, NA_real_,
                                        .data$n_physicians)) |>
    dplyr::rename(year = "puf_year") |>
    dplyr::arrange(.data$year, .data$surgeon_group)
}

#' Compare the urogynecologist proportion in two neighboring years
#'
#' Gives the change in the proportion of observed sling services performed by
#' urogynecologists, with a 95% interval from resampling physicians. A physician
#' seen in both years is drawn with both, because the years are not independent.
#' The reading follows EARLIER_YEARS_PLAN.md.
#'
#' @param volume_rows Tibble with `Rndrng_NPI`, `puf_year`, `specialty_group`
#'   and `n_services`.
#' @param first_year,last_year The two years.
#' @param n_resamples How many times physicians are resampled.
#' @param seed Random seed, so the interval can be repeated.
#' @param verbose `TRUE` logs the inputs and the table to the console.
#'
#' @return One-row tibble: both years, `first_pct`, `last_pct`, `points`,
#'   `low`, `high` and `reading`.
#'
#' @importFrom assertthat assert_that is.count is.number
#' @importFrom dplyr filter summarise mutate
#' @importFrom purrr map_dbl
#' @importFrom stats quantile rmultinom
#'
#' @examples
#' toy_rows <- tidyr::expand_grid(person = 1:100, puf_year = 2012:2013) |>
#'   dplyr::mutate(
#'     Rndrng_NPI = as.character(person),
#'     specialty_group = ifelse(person <= 50, "URPS (OB/GYN)", "Urology"),
#'     n_services = ifelse(person <= 50 & puf_year == 2013, 40, 20)
#'   )
#' # Example 1: a clear rise, from 50% to 66.7%
#' compare_early_change(toy_rows, first_year = 2012, last_year = 2013,
#'                      n_resamples = 200, seed = 1, verbose = FALSE)$points
#' #> [1] 16.66667
#'
#' # Example 2: the reading in words
#' compare_early_change(toy_rows, first_year = 2012, last_year = 2013,
#'                      n_resamples = 200, seed = 1, verbose = FALSE)$reading
#' #> [1] "The proportion was already rising between 2012 and 2013"
#'
#' # Example 3: no change, with the log in the console
#' compare_early_change(dplyr::mutate(toy_rows, n_services = 20),
#'                      first_year = 2012, last_year = 2013,
#'                      n_resamples = 200, seed = 1, verbose = TRUE)
#' @export
compare_early_change <- function(volume_rows, first_year = 2012,
                                 last_year = 2013, n_resamples = 1000,
                                 seed = 57288, verbose = TRUE) {
  check_verbose(verbose)
  check_table(volume_rows, c("Rndrng_NPI", "puf_year", "specialty_group",
                             "n_services"), c("Rndrng_NPI", "puf_year"),
              "Physician-years")
  assertthat::assert_that(assertthat::is.count(n_resamples),
                          assertthat::is.number(seed),
                          all(c(first_year, last_year) %in%
                                volume_rows$puf_year))
  log_step("Inputs: ", nrow(volume_rows), " physician-years, ", first_year,
           " against ", last_year, ", ", n_resamples, " resamples",
           verbose = verbose)
  people <- volume_rows |>
    dplyr::filter(.data$puf_year %in% c(first_year, last_year)) |>
    add_surgeon_group() |>
    dplyr::mutate(is_first = .data$puf_year == first_year) |>
    dplyr::summarise(
      urps_first = sum(.data$n_services[.data$is_first &
                                          .data$is_urogynecologist]),
      all_first = sum(.data$n_services[.data$is_first]),
      urps_last = sum(.data$n_services[!.data$is_first &
                                         .data$is_urogynecologist]),
      all_last = sum(.data$n_services[!.data$is_first]), .by = "Rndrng_NPI"
    )
  shares_of <- function(times_drawn) {
    c(first = 100 * sum(times_drawn * people$urps_first) /
        sum(times_drawn * people$all_first),
      last = 100 * sum(times_drawn * people$urps_last) /
        sum(times_drawn * people$all_last))
  }
  n_people <- nrow(people)
  observed <- shares_of(rep(1, n_people))
  set.seed(seed)
  resampled_points <- purrr::map_dbl(seq_len(n_resamples), function(draw) {
    resampled <- shares_of(
      stats::rmultinom(1, n_people, rep(1, n_people))[, 1]
    )
    resampled[["last"]] - resampled[["first"]]
  })
  limits <- stats::quantile(resampled_points, c(.025, .975), names = FALSE)
  years_text <- paste("between", first_year, "and", last_year)
  change <- tibble::tibble(
    first_year = first_year, last_year = last_year,
    first_pct = observed[["first"]], last_pct = observed[["last"]],
    points = observed[["last"]] - observed[["first"]],
    low = limits[1], high = limits[2]
  ) |>
    dplyr::mutate(reading = dplyr::case_when(
      .data$low > 0 ~ paste("The proportion was already rising", years_text),
      .data$high < 0 ~ paste("The proportion was not rising", years_text),
      TRUE ~ "One earlier year can't tell"
    ))
  log_table(change, "Change in the urogynecologist proportion", verbose)
  change
}

#' @noRd
compare_start_years <- function(volume_rows, start_years = c(2013, 2012)) {
  yearly_shares <- volume_rows |>
    add_surgeon_group() |>
    dplyr::summarise(
      share = 100 * sum(.data$n_services[.data$is_urogynecologist]) /
        sum(.data$n_services), .by = "puf_year"
    ) |>
    dplyr::rename(year = "puf_year")
  purrr::map(start_years, function(start_year) {
    estimate_share_slope(
      dplyr::filter(yearly_shares, .data$year >= start_year),
      paste(start_year, "to 2023")
    ) |>
      dplyr::mutate(first_year = start_year, .before = 1)
  }) |>
    dplyr::bind_rows()
}

# ---- From files to tables ----

#' @noRd
gather_specialty_cells <- function(input_paths, data_years, verbose = TRUE,
                                   extract_folder = "specialty_slings",
                                   extra_columns = character(0)) {
  # each big file is read once; the small extract holds no physicians
  purrr::map(data_years, function(data_year) {
    extract_path <- name_year_extract(input_paths, data_year, extract_folder)
    if (!file.exists(extract_path)) {
      save_year_extract(
        find_specialty_file(input_paths$raw_folder, data_year), input_paths,
        data_year, verbose, extract_folder, extra_columns
      )
    }
    readRDS(extract_path)
  }) |>
    dplyr::bind_rows()
}

#' @noRd
build_specialty_tables <- function(sling_cells, national_totals,
                                   verbose = TRUE) {
  total_check <- check_specialty_totals(sling_cells, national_totals, verbose)
  specialty_counts <- count_specialty_year(sling_cells)
  log_table(specialty_counts, "Surgeons' slings by specialty", verbose)
  urology_shares <- calculate_urology_share(specialty_counts,
                                            hidden_row_values, verbose)
  specialty_reading <- read_specialty_trend(
    urology_shares,
    # a file that drops small rows would look as if nothing were hidden
    all(total_check$n_hidden_rows > 0)
  )
  log_table(specialty_reading, "Before and after 2012", verbose)
  list(specialty_totals = total_check, specialty_counts = specialty_counts,
       urology_shares = urology_shares, specialty_reading = specialty_reading)
}

#' Add 2010 to 2012 to the sling study as a supporting check
#'
#' Part 1 follows slings by Medicare specialty from 2010, using public files
#' that hold no physicians. Part 2 adds the 2012 surgeon file, if it is there,
#' and uses the paper's own groups. Nothing in the 2013 to 2023 analysis is
#' changed: the run stops if its totals move. Only group totals are written.
#'
#' @param input_paths Named list of paths from `default_input_paths()`. The
#'   specialty files and the 2012 file are looked for in its `raw_folder`.
#' @param step "download" (fetches the specialty files one at a time, keeps
#'   their sling rows and removes each download, always leaving 20 GB free),
#'   "check" (shows row counts, no results), "trial" (200 physicians, 50
#'   resamples) or "full".
#' @param specialty_files Tibble with `year` and `url` of the specialty files.
#' @param ascertainment_path Table with Medicare's yearly national totals.
#' @param known_totals Physicians and services already reported for 2013 to
#'   2023.
#' @param least_2012_rows Fewest rows a whole 2012 surgeon file can have.
#' @param n_resamples Resamples in the full step.
#' @param seed Random seed.
#' @param verbose `TRUE` logs inputs, steps, tables and file paths.
#'
#' @return Named list of the tables written, or `NULL` for "download" and
#'   "check", invisibly.
#'
#' @importFrom assertthat assert_that is.count
#' @importFrom dplyr filter bind_rows
#' @importFrom purrr map iwalk pwalk
#' @importFrom readr read_csv write_csv read_csv_chunked read_delim_chunked
#'
#' @examples
#' \dontrun{
#' study_paths <- default_input_paths()
#' addresses <- readr::read_csv("inputs/specialty_file_addresses.csv")
#' national_path <- "tables/table_s1_ascertainment_by_year.csv"
#' # Example 1: fetch the specialty files, one at a time
#' run_earlier_years(
#'   input_paths = study_paths, step = "download",
#'   specialty_files = addresses, ascertainment_path = national_path,
#'   known_totals = c(1507, 139296), least_2012_rows = 9e6,
#'   n_resamples = 1000, seed = 57288, verbose = TRUE
#' )
#' # Example 2: are the files whole? No results are shown
#' run_earlier_years(
#'   input_paths = study_paths, step = "check",
#'   specialty_files = addresses, ascertainment_path = national_path,
#'   known_totals = c(1507, 139296), least_2012_rows = 9e6,
#'   n_resamples = 1000, seed = 57288, verbose = TRUE
#' )
#' # Example 3: the full run, keeping the answer to part 1
#' run_earlier_years(
#'   input_paths = study_paths, step = "full",
#'   specialty_files = addresses, ascertainment_path = national_path,
#'   known_totals = c(1507, 139296), least_2012_rows = 9e6,
#'   n_resamples = 1000, seed = 57288, verbose = TRUE
#' )$specialty_reading
#' }
#' @export
run_earlier_years <- function(input_paths,
                              step = c("download", "check", "trial", "full"),
                              specialty_files,
                              ascertainment_path =
                                "tables/table_s1_ascertainment_by_year.csv",
                              known_totals = c(1507, 139296),
                              least_2012_rows = 9e6, n_resamples = 1000,
                              seed = 57288, verbose = TRUE) {
  step <- match.arg(step)
  check_verbose(verbose)
  assertthat::assert_that(is.list(input_paths), is.data.frame(specialty_files),
                          assertthat::is.count(n_resamples),
                          file.exists(ascertainment_path))
  log_step("Inputs: step ", step, ", raw folder ", input_paths$raw_folder,
           ", years ", paste(range(specialty_files$year), collapse = " to "),
           verbose = verbose)
  if (step == "download") {
    download_specialty_slings(specialty_files, input_paths, ask_file_size,
                              ask_free_space, 20e9, verbose)
    return(invisible(NULL))
  }
  sling_cells <- gather_specialty_cells(input_paths, specialty_files$year,
                                        verbose)
  old_rows <- load_old_surgeon_rows(input_paths, least_2012_rows, verbose)
  if (step == "check") {
    log_step("Check passed. 2012 surgeon file: ",
             if (is.null(old_rows)) "not found" else
               paste(nrow(old_rows), "sling rows"), verbose = verbose)
    return(invisible(NULL))
  }
  # everything is worked out before anything is written
  earlier_tables <- build_specialty_tables(
    sling_cells, readr::read_csv(ascertainment_path, show_col_types = FALSE),
    verbose
  )
  if (!is.null(old_rows)) {
    volume_rows <- build_early_volume(old_rows, input_paths, known_totals,
                                      verbose)
    if (step == "trial") {
      set.seed(seed)
      trial_ids <- sample(unique(volume_rows$Rndrng_NPI),
                          min(200, dplyr::n_distinct(volume_rows$Rndrng_NPI)))
      volume_rows <- dplyr::filter(volume_rows, .data$Rndrng_NPI %in% trial_ids)
      n_resamples <- min(50, n_resamples)
    }
    earlier_tables <- c(earlier_tables, list(
      surgeon_groups = summarise_early_groups(volume_rows),
      surgeon_change = compare_early_change(volume_rows, 2012, 2013,
                                            n_resamples, seed, verbose),
      surgeon_trend = compare_start_years(volume_rows, c(2013, 2012))
    ))
  }
  tables_folder <- file.path(input_paths$tables_folder, "earlier_years",
                             if (step == "trial") "trial" else "")
  purrr::iwalk(earlier_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished the ", step, " step", verbose = verbose)
  invisible(earlier_tables)
}
