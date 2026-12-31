# Check any CSV file or series of NPIs against two free Medicare lists:
#   check_npi_deactivated()  the registry's report of deactivated NPIs
#   check_npi_opted_out()    Medicare's monthly opt-out lists

# ---- Reading the NPIs ----

#' @noRd
has_valid_check_digit <- function(npi_text) {
  # the last digit of an NPI follows from the first nine (Luhn, prefix 80840)
  purrr::map_lgl(clean_npis(npi_text), function(npi) {
    if (is.na(npi)) return(FALSE)
    digits <- as.integer(strsplit(npi, "")[[1]])
    doubled <- digits[c(1, 3, 5, 7, 9)] * 2
    (24 + sum(doubled - 9 * (doubled > 9)) + sum(digits[c(2, 4, 6, 8, 10)])) %%
      10 == 0
  })
}

#' @noRd
find_npi_column <- function(column_names, npi_column) {
  if (!is.null(npi_column)) {
    assertthat::assert_that(
      assertthat::is.string(npi_column), npi_column %in% column_names,
      msg = paste0("The file has no column called ", npi_column,
                   ". It has: ", paste(column_names, collapse = ", "))
    )
    return(npi_column)
  }
  lower_names <- stringr::str_to_lower(column_names)
  candidates <- column_names[lower_names == "npi"]
  if (length(candidates) == 0) {
    candidates <- column_names[stringr::str_detect(lower_names, "npi")]
  }
  assertthat::assert_that(
    length(candidates) == 1,
    msg = paste0("Say which column holds the NPIs with npi_column. ",
                 "The file has: ", paste(column_names, collapse = ", "))
  )
  candidates
}

#' @noRd
read_npi_csv <- function(csv_path, npi_column) {
  read_as_text <- function(has_heading) {
    readr::read_csv(
      csv_path, col_names = has_heading, show_col_types = FALSE,
      progress = FALSE, name_repair = "minimal",
      col_types = readr::cols(.default = readr::col_character())
    )
  }
  csv_rows <- read_as_text(TRUE)
  # a file without a heading would lose its first doctor
  is_npi <- !is.na(clean_npis(names(csv_rows)))
  if (any(is_npi)) {
    csv_rows <- read_as_text(FALSE)
    if (sum(is_npi) == 1) names(csv_rows)[is_npi] <- "npi"
  }
  assertthat::assert_that(!anyDuplicated(names(csv_rows)),
                          msg = "Two columns in the file have the same name")
  list(npi_rows = csv_rows,
       npi_column = find_npi_column(names(csv_rows), npi_column))
}

#' @noRd
read_npi_source <- function(npi_source, npi_column, verbose = TRUE) {
  if (is.factor(npi_source)) npi_source <- as.character(npi_source)
  assertthat::assert_that(length(npi_source) > 0,
                          msg = "Give at least one NPI, or a CSV file")
  is_path <- assertthat::is.string(npi_source) && !is.na(npi_source) &&
    stringr::str_detect(npi_source, "(?i)\\.csv$")
  if (is_path) {
    assertthat::assert_that(file.exists(npi_source),
                            msg = paste("No file at", npi_source))
    npi_input <- read_npi_csv(npi_source, npi_column)
    log_step("Input: ", npi_source, ", column ", npi_input$npi_column,
             verbose = verbose)
  } else {
    assertthat::assert_that(
      is.character(npi_source) || is.numeric(npi_source) ||
        all(is.na(npi_source)),
      msg = "Give NPIs as text or numbers, or the path of one CSV file"
    )
    npi_text <- if (is.numeric(npi_source)) clean_npis(npi_source) else
      as.character(npi_source)
    npi_input <- list(npi_rows = tibble::tibble(npi = npi_text),
                      npi_column = "npi")
    log_step("Input: a series of NPIs", verbose = verbose)
  }
  npi_input$npis <- npi_input$npi_rows[[npi_input$npi_column]]
  npi_input$is_valid <- has_valid_check_digit(npi_input$npis)
  log_step(length(npi_input$npis), " rows, ",
           dplyr::n_distinct(npi_input$npis, na.rm = TRUE), " different NPIs, ",
           sum(!npi_input$is_valid), " missing or mistyped", verbose = verbose)
  npi_input
}

#' @noRd
add_findings <- function(npi_input, findings, save_to, verbose) {
  assertthat::assert_that(nrow(findings) == nrow(npi_input$npi_rows))
  findings <- dplyr::mutate(findings, npi_is_valid = npi_input$is_valid,
                            .before = 1)
  replaced <- intersect(names(npi_input$npi_rows), names(findings))
  if (length(replaced) > 0) {
    log_step("Replaced columns: ", paste(replaced, collapse = ", "),
             verbose = verbose)
  }
  checked_rows <- npi_input$npi_rows |>
    dplyr::select(!dplyr::any_of(replaced)) |>
    dplyr::bind_cols(findings)
  if (!is.null(save_to)) {
    readr::write_csv(checked_rows, save_to, na = "")
    log_step("Saved ", normalizePath(save_to), ", ", nrow(checked_rows),
             " rows", verbose = verbose)
  }
  checked_rows
}

#' @noRd
check_save_path <- function(save_to) {
  # asked before any download, and never over a file that exists
  assertthat::assert_that(is.null(save_to) || assertthat::is.string(save_to))
  assertthat::assert_that(is.null(save_to) || !file.exists(save_to),
                          msg = paste("There is already a file at", save_to))
}

# ---- Getting the lists ----

#' @noRd
get_deactivation_report <- function(report_folder, update_lists, verbose) {
  dated_folders <- sort(list.dirs(report_folder, recursive = FALSE))
  if (update_lists || length(dated_folders) == 0) {
    newest <- find_newest_report()
    dated_folder <- file.path(report_folder, format(newest$report_date))
    return(download_deactivation_report(dated_folder, newest$address,
                                        verbose = verbose))
  }
  report_path <- list.files(dplyr::last(dated_folders), full.names = TRUE,
                            pattern = "(?i)\\.(xlsx|csv)$")
  assertthat::assert_that(
    length(report_path) == 1,
    msg = paste("Not exactly one report in", dplyr::last(dated_folders))
  )
  log_step("Using the report of ", basename(dplyr::last(dated_folders)),
           ". For a newer one, set update_lists = TRUE", verbose = verbose)
  report_path
}

#' @noRd
read_optout_catalog <- function(catalog_address) {
  catalog <- jsonlite::read_json(catalog_address)
  list_title <- "^Opt Out Affidavits"
  is_optout <- purrr::map_lgl(catalog$dataset, function(entry) {
    isTRUE(stringr::str_detect(purrr::pluck(entry, "title", .default = ""),
                               list_title))
  })
  # the month stands in the title of the dataset, or of the file in it
  catalog_lists <- purrr::map(catalog$dataset[is_optout], function(entry) {
    purrr::map(entry$distribution, function(one_file) {
      titles <- c(purrr::pluck(one_file, "title", .default = NA_character_),
                  entry$title)
      tibble::tibble(
        list_month = dplyr::first(stats::na.omit(
          stringr::str_extract(titles, "20\\d{2}-\\d{2}")
        ), default = NA_character_),
        url = purrr::pluck(one_file, "downloadURL", .default = NA_character_)
      )
    }) |>
      dplyr::bind_rows()
  }) |>
    dplyr::bind_rows()
  assertthat::assert_that(nrow(catalog_lists) > 0,
                          msg = "The catalog names no opt-out lists")
  catalog_lists |>
    dplyr::filter(!is.na(.data$list_month),
                  stringr::str_detect(.data$url, "(?i)\\.csv$")) |>
    dplyr::arrange(.data$list_month) |>
    dplyr::distinct(.data$list_month, .keep_all = TRUE)
}

#' @noRd
read_optout_catalog_or_saved <- function(catalog_address, saved_file,
                                         verbose = TRUE) {
  tryCatch(
    suppressWarnings(read_optout_catalog(catalog_address)),
    error = function(failure) {
      log_step("Medicare's catalog can't be read (", conditionMessage(failure),
               "). Using the addresses in ", saved_file, verbose = verbose)
      assertthat::assert_that(file.exists(saved_file),
                              msg = paste("No saved addresses at", saved_file))
      readr::read_csv(saved_file, col_types = "cc")
    }
  )
}

#' @noRd
get_optout_lists <- function(optout_folder, update_lists, verbose) {
  has_lists <- length(list.files(optout_folder, pattern = "\\.csv$")) > 0
  if (update_lists || !has_lists) {
    address_file <- tempfile(fileext = ".csv")
    on.exit(unlink(address_file), add = TRUE)
    read_optout_catalog_or_saved(
      "https://data.cms.gov/data.json",
      file.path("inputs", "optout_list_addresses.csv"), verbose
    ) |>
      readr::write_csv(address_file)
    download_optout_lists(optout_folder, address_file, verbose = verbose)
  }
  optout_folder
}

# ---- The two checks ----

#' Check NPIs against the list of deactivated NPIs
#'
#' The registry's report gives a date but no reason: a doctor may have retired,
#' died, or closed the number for another cause. `FALSE` does not show that a
#' doctor still works, because many retired doctors keep their number.
#'
#' @param npi_source Either the path of one CSV file, or a series of NPIs as
#'   text or numbers. Repeats are allowed.
#' @param list_folder Folder where the lists are kept. The first call downloads
#'   the newest report into it, which needs the internet. Later calls reuse it.
#' @param npi_column Name of the column that holds the NPIs in the CSV file.
#'   `NULL` takes the column called NPI, or the only one with NPI in its name.
#' @param save_to Path of a new CSV file for the answer, or `NULL` to save
#'   nothing. A file that exists is never replaced.
#' @param update_lists Logical. Look for a newer report first?
#' @param smallest_report The report must have at least this many rows. A
#'   shorter one is taken for a broken download.
#' @param verbose Logical. Log the input, each step, the counts and every file
#'   path to the console?
#'
#' @return Tibble with one row for each NPI, in the order given. A CSV file
#'   keeps its own columns, as text. New columns:
#' * `npi_is_valid`: is it a possible NPI, with the right check digit?
#' * `is_deactivated`: `NA` if the number is missing or can't be an NPI.
#' * `deactivated_on`: the date, if deactivated.
#'
#' @importFrom assertthat assert_that is.flag is.string noNA
#' @importFrom dplyr any_of bind_cols last mutate n_distinct select
#' @importFrom purrr map_lgl
#' @importFrom readr col_character cols read_csv write_csv
#' @importFrom stringr str_detect str_to_lower
#' @importFrom tibble tibble
#'
#' @examples
#' # A made-up report, so that nothing is downloaded
#' example_folder <- file.path(tempdir(), "npi_lists")
#' report_folder <- file.path(example_folder, "deactivated", "2026-12-14")
#' dir.create(report_folder, recursive = TRUE, showWarnings = FALSE)
#' readr::write_lines(
#'   c("NPPES Deactivated Records,", "NPI,NPPES Deactivation Date",
#'     "1234567893,05/03/2019"),
#'   file.path(report_folder, "report.csv")
#' )
#'
#' # 1. A series of NPIs
#' check_npi_deactivated(
#'   npi_source = c("1234567893", "1000000004"),
#'   list_folder = example_folder, npi_column = NULL, save_to = NULL,
#'   update_lists = FALSE, smallest_report = 1, verbose = FALSE
#' )
#' #> # A tibble: 2 x 4
#' #>   npi        npi_is_valid is_deactivated deactivated_on
#' #>   <chr>      <lgl>        <lgl>          <date>
#' #> 1 1234567893 TRUE         TRUE           2019-05-03
#' #> 2 1000000004 TRUE         FALSE          NA
#'
#' # 2. A CSV file, with the answer saved as a new file
#' doctors_path <- tempfile(fileext = ".csv")
#' readr::write_lines(
#'   c("doctor,surgeon_npi", "A,1234567893", "B,1000000004"), doctors_path
#' )
#' check_npi_deactivated(
#'   npi_source = doctors_path, list_folder = example_folder,
#'   npi_column = "surgeon_npi", save_to = tempfile(fileext = ".csv"),
#'   update_lists = FALSE, smallest_report = 1, verbose = FALSE
#' )
#' #> # A tibble: 2 x 5
#' #>   doctor surgeon_npi npi_is_valid is_deactivated deactivated_on
#' #>   <chr>  <chr>       <lgl>        <lgl>          <date>
#' #> 1 A      1234567893  TRUE         TRUE           2019-05-03
#' #> 2 B      1000000004  TRUE         FALSE          NA
#'
#' # 3. Numbers, one of them mistyped, with a log
#' check_npi_deactivated(
#'   npi_source = c(1234567893, 1234567839), list_folder = example_folder,
#'   npi_column = NULL, save_to = NULL, update_lists = FALSE,
#'   smallest_report = 1, verbose = TRUE
#' )$npi_is_valid
#' #> [09:00:00] Input: a series of NPIs
#' #> [09:00:00] 2 rows, 2 different NPIs, 1 missing or mistyped
#' #> [09:00:00] Deactivated: 1 of 2 rows
#' #> [1]  TRUE FALSE
#' @export
check_npi_deactivated <- function(npi_source, list_folder = "npi_lists",
                                  npi_column = NULL, save_to = NULL,
                                  update_lists = FALSE,
                                  smallest_report = 100000, verbose = TRUE) {
  assertthat::assert_that(
    assertthat::is.string(list_folder), assertthat::is.flag(verbose),
    assertthat::noNA(verbose), assertthat::is.flag(update_lists)
  )
  check_save_path(save_to)
  npi_input <- read_npi_source(npi_source, npi_column, verbose)
  report_path <- get_deactivation_report(
    file.path(list_folder, "deactivated"), update_lists, verbose
  )
  findings <- find_deactivated_npis(
    npi_input$npis, report_path, by_date = Sys.Date(), smallest_report,
    verbose = FALSE
  ) |>
    dplyr::select("is_deactivated", "deactivated_on")
  log_step("Deactivated: ", sum(findings$is_deactivated, na.rm = TRUE), " of ",
           nrow(findings), " rows", verbose = verbose)
  add_findings(npi_input, findings, save_to, verbose)
}

#' Check NPIs against Medicare's opt-out lists
#'
#' Reads Medicare's monthly lists together, so it also finds doctors who opted
#' out and came back. The lists start in April 2023: an opt-out that ended
#' before then can't be seen.
#'
#' @inheritParams check_npi_deactivated
#' @param window_start,window_end Dates. `is_opted_out` says whether the doctor
#'   was opted out on any day from the first to the second. Both are today
#'   unless you say otherwise.
#'
#' @return Tibble with one row for each NPI, in the order given. A CSV file
#'   keeps its own columns, as text. New columns:
#' * `npi_is_valid`: is it a possible NPI, with the right check digit?
#' * `is_opted_out`: `NA` if the number is missing or can't be an NPI.
#' * `optout_status`, `first_opted_out_on`, `latest_opted_out_on`, `ended_by`
#'   and `n_periods`: see [find_medicare_optouts()].
#'
#' @importFrom assertthat assert_that is.flag is.string noNA
#' @importFrom dplyr arrange bind_rows distinct filter first select
#' @importFrom jsonlite read_json
#' @importFrom purrr map map_lgl pluck
#' @importFrom readr read_csv write_csv
#' @importFrom rlang .data
#' @importFrom stringr str_detect str_extract
#' @importFrom tibble tibble
#'
#' @examples
#' # One made-up list, so that nothing is downloaded
#' example_folder <- file.path(tempdir(), "npi_lists")
#' optout_folder <- file.path(example_folder, "optout")
#' dir.create(optout_folder, recursive = TRUE, showWarnings = FALSE)
#' readr::write_lines(
#'   c("NPI,Optout Effective Date,Optout End Date",
#'     "1000000004,03/10/2015,03/10/2035"),
#'   file.path(optout_folder, "optout_2026-10.csv")
#' )
#'
#' # 1. A series of NPIs: who is opted out today?
#' check_npi_opted_out(
#'   npi_source = c("1000000004", "1234567893"),
#'   list_folder = example_folder, npi_column = NULL, save_to = NULL,
#'   window_start = Sys.Date(), window_end = Sys.Date(),
#'   update_lists = FALSE, verbose = FALSE
#' ) |>
#'   dplyr::select("npi", "is_opted_out", "optout_status")
#' #> # A tibble: 2 x 3
#' #>   npi        is_opted_out optout_status
#' #>   <chr>      <lgl>        <chr>
#' #> 1 1000000004 TRUE         Still opted out
#' #> 2 1234567893 FALSE        Not on any list
#'
#' # 2. A CSV file, and an earlier period
#' doctors_path <- tempfile(fileext = ".csv")
#' readr::write_lines(c("doctor,npi", "A,1000000004"), doctors_path)
#' check_npi_opted_out(
#'   npi_source = doctors_path, list_folder = example_folder,
#'   npi_column = "npi", save_to = tempfile(fileext = ".csv"),
#'   window_start = as.Date("2013-01-01"), window_end = as.Date("2014-12-31"),
#'   update_lists = FALSE, verbose = FALSE
#' )$is_opted_out
#' #> [1] FALSE
#'
#' # 3. One number, with a log
#' check_npi_opted_out(
#'   npi_source = 1000000004, list_folder = example_folder,
#'   npi_column = NULL, save_to = NULL, window_start = as.Date("2022-01-01"),
#'   window_end = as.Date("2023-12-31"), update_lists = FALSE, verbose = TRUE
#' )$first_opted_out_on
#' #> [09:00:00] Input: a series of NPIs
#' #> [09:00:00] 1 rows, 1 different NPIs, 0 missing or mistyped
#' #> [09:00:00] Looking up 1 doctors, window 2022-01-01 to 2023-12-31
#' #> [1] "2015-03-10"
#' @export
check_npi_opted_out <- function(npi_source, list_folder = "npi_lists",
                                npi_column = NULL, save_to = NULL,
                                window_start = Sys.Date(),
                                window_end = Sys.Date(),
                                update_lists = FALSE, verbose = TRUE) {
  assertthat::assert_that(
    assertthat::is.string(list_folder), assertthat::is.flag(verbose),
    assertthat::noNA(verbose), assertthat::is.flag(update_lists)
  )
  check_save_path(save_to)
  npi_input <- read_npi_source(npi_source, npi_column, verbose)
  optout_folder <- get_optout_lists(file.path(list_folder, "optout"),
                                    update_lists, verbose)
  findings <- find_medicare_optouts(
    as.character(npi_input$npis), optout_folder, window_start, window_end,
    verbose
  ) |>
    dplyr::select(is_opted_out = "opted_out_in_window", "optout_status",
                  "first_opted_out_on", "latest_opted_out_on", "ended_by",
                  "n_periods")
  add_findings(npi_input, findings, save_to, verbose)
}
