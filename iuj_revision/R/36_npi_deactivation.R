# Which doctors have a deactivated NPI?
# Medicare's NPI registry publishes one report a month with every NPI that is
# deactivated now, and the date. It gives no reason: a doctor may have retired,
# died, or closed the number for another cause. A retired doctor often keeps an
# active NPI, so an active NPI does not show that a doctor still works.

#' @noRd
read_deactivation_dates <- function(date_text) {
  date_text <- dplyr::na_if(stringr::str_trim(as.character(date_text)), "")
  day_number <- suppressWarnings(as.numeric(date_text))
  read_dates <- dplyr::coalesce(
    as.Date(date_text, format = "%m/%d/%Y"),
    as.Date(date_text, format = "%Y-%m-%d"),
    # Excel counts days from the end of 1899
    as.Date(floor(day_number), origin = "1899-12-30")
  )
  n_unread <- sum(is.na(read_dates) & !is.na(date_text))
  assertthat::assert_that(
    n_unread == 0,
    msg = paste0("Stop. ", n_unread, " deactivation dates can't be read.")
  )
  read_dates
}

#' @noRd
read_report_sheet <- function(report_path) {
  # the first line is a title, so no headings are taken from the file itself
  sheet_rows <- if (stringr::str_detect(report_path, "(?i)\\.csv$")) {
    readr::read_csv(
      report_path, col_names = FALSE, show_col_types = FALSE, progress = FALSE,
      col_types = readr::cols(.default = readr::col_character())
    ) |>
      suppressWarnings()
  } else {
    openxlsx::read.xlsx(report_path, sheet = 1, colNames = FALSE,
                        skipEmptyCols = FALSE)
  }
  sheet_rows |>
    tibble::as_tibble(.name_repair = "minimal") |>
    dplyr::mutate(dplyr::across(dplyr::everything(), as.character))
}

#' @noRd
read_deactivation_report <- function(report_path, smallest_report = 100000,
                                     max_unusable_pct = 1, verbose = TRUE) {
  assertthat::assert_that(assertthat::is.string(report_path),
                          file.exists(report_path))
  sheet_rows <- read_report_sheet(report_path)
  first_column <- stringr::str_to_upper(stringr::str_trim(sheet_rows[[1]]))
  heading_row <- which(first_column == "NPI")[1]
  assertthat::assert_that(
    !is.na(heading_row), ncol(sheet_rows) >= 2,
    isTRUE(stringr::str_detect(sheet_rows[[2]][heading_row],
                               stringr::regex("deactivation", TRUE))),
    msg = paste("Stop. No headings NPI and Deactivation Date in",
                basename(report_path))
  )
  listed_rows <- dplyr::slice_tail(sheet_rows,
                                   n = nrow(sheet_rows) - heading_row)
  assertthat::assert_that(
    nrow(listed_rows) >= smallest_report,
    msg = paste0("Stop. The report looks cut short: ", nrow(listed_rows),
                 " rows, at least ", smallest_report, " expected.")
  )
  report_rows <- tibble::tibble(
    npi = clean_npis(listed_rows[[1]]),
    deactivated_on = read_deactivation_dates(listed_rows[[2]])
  )
  n_unusable <- sum(is.na(report_rows$npi))
  assertthat::assert_that(
    100 * n_unusable / nrow(report_rows) <= max_unusable_pct,
    msg = paste0("Stop. ", n_unusable, " rows have no usable NPI.")
  )
  # one row for each NPI, with its first date
  tidy_report <- report_rows |>
    dplyr::filter(!is.na(.data$npi)) |>
    dplyr::arrange(.data$npi, .data$deactivated_on) |>
    dplyr::distinct(.data$npi, .keep_all = TRUE)
  log_step("Read ", report_path, ": ", nrow(listed_rows), " rows, ",
           nrow(tidy_report), " NPIs, ", n_unusable, " unusable, ",
           sum(is.na(tidy_report$deactivated_on)), " without a date",
           verbose = verbose)
  tidy_report
}

#' @noRd
hide_small <- function(n_found, smallest_shown = 11) {
  ifelse(n_found > 0 & n_found < smallest_shown, paste0("<", smallest_shown),
         as.character(n_found))
}

#' Find which doctors have a deactivated NPI
#'
#' Looks National Provider Identifiers (NPIs) up in the registry's monthly
#' report of deactivated numbers. The report gives a date but no reason, so a
#' match does not show why the number was closed. No match does not show that a
#' doctor still works, because many retired doctors keep their number.
#'
#' @param physician_npis Character or numeric vector of 10-digit NPIs.
#'   Repeats are allowed. A missing or unusable number gets `NA`, never
#'   `FALSE`.
#' @param report_path Path of the report, an Excel or CSV file.
#'   [download_deactivation_report()] gets it.
#' @param by_date Date. `deactivated_by_date` says whether the number was
#'   deactivated on or before this day.
#' @param smallest_report The report must have at least this many rows. A
#'   shorter one is taken for a broken download.
#' @param verbose Logical. Log inputs, steps and counts to the console? No NPI
#'   is ever logged, and totals of 1 to 10 are hidden.
#'
#' @return Tibble with one row for each element of `physician_npis`, in the
#'   same order: `npi`, `is_deactivated`, `deactivated_on` and
#'   `deactivated_by_date` (`NA` if the report gives no date).
#'
#' @importFrom assertthat assert_that is.date is.flag is.number is.string noNA
#' @importFrom dplyr across arrange coalesce distinct everything filter
#'   left_join mutate na_if select slice_tail
#' @importFrom openxlsx read.xlsx
#' @importFrom readr col_character cols read_csv
#' @importFrom rlang .data
#' @importFrom stringr regex str_detect str_to_upper str_trim
#' @importFrom tibble as_tibble tibble
#'
#' @examples
#' # A made-up report with a title line, as in the real one
#' toy_report <- file.path(tempdir(), "toy_report.csv")
#' readr::write_lines(
#'   c("NPPES Deactivated Records,", "NPI,NPPES Deactivation Date",
#'     "1000000001,05/03/2019", "1000000002,02/01/2025"),
#'   toy_report
#' )
#'
#' # 1. Who had a deactivated number by the end of 2023?
#' find_deactivated_npis(
#'   physician_npis = c("1000000001", "1000000002", "1000000003"),
#'   report_path = toy_report, by_date = as.Date("2023-12-31"),
#'   smallest_report = 2, verbose = FALSE
#' )
#' #> # A tibble: 3 x 4
#' #>   npi        is_deactivated deactivated_on deactivated_by_date
#' #>   <chr>      <lgl>          <date>         <lgl>
#' #> 1 1000000001 TRUE           2019-05-03     TRUE
#' #> 2 1000000002 TRUE           2025-02-01     FALSE
#' #> 3 1000000003 FALSE          NA             FALSE
#'
#' # 2. A later day, and numbers instead of text
#' find_deactivated_npis(
#'   physician_npis = 1000000002, report_path = toy_report,
#'   by_date = as.Date("2026-12-14"), smallest_report = 2, verbose = FALSE
#' )$deactivated_by_date
#' #> [1] TRUE
#'
#' # 3. A missing number, with every step logged
#' find_deactivated_npis(
#'   physician_npis = c("1000000001", NA), report_path = toy_report,
#'   by_date = as.Date("2023-12-31"), smallest_report = 2, verbose = TRUE
#' )$is_deactivated
#' #> [09:00:00] Looking up 2 doctors, by 2023-12-31
#' #> [09:00:00] Read .../toy_report.csv: 2 rows, 2 NPIs, 0 unusable, ...
#' #> [09:00:00] Deactivated: <11 of 2; no usable NPI: 1
#' #> [1] TRUE   NA
#' @export
find_deactivated_npis <- function(physician_npis, report_path,
                                  by_date = as.Date("2023-12-31"),
                                  smallest_report = 100000, verbose = TRUE) {
  assertthat::assert_that(assertthat::is.flag(verbose),
                          assertthat::noNA(verbose),
                          assertthat::is.number(smallest_report))
  assertthat::assert_that(
    is.character(physician_npis) || is.numeric(physician_npis) ||
      all(is.na(physician_npis)),
    msg = "physician_npis must be text or numbers"
  )
  assertthat::assert_that(
    assertthat::is.date(by_date), length(by_date) == 1, !is.na(by_date),
    msg = "by_date must be one date"
  )
  log_step("Looking up ", length(physician_npis), " doctors, by ", by_date,
           verbose = verbose)
  looked_up <- tibble::tibble(npi = as.character(clean_npis(physician_npis)))
  report_rows <- read_deactivation_report(report_path, smallest_report,
                                          verbose = verbose)
  physician_rows <- looked_up |>
    dplyr::left_join(
      dplyr::mutate(report_rows, is_deactivated = TRUE), by = "npi",
      na_matches = "never", relationship = "many-to-one"
    ) |>
    dplyr::mutate(
      is_deactivated = ifelse(is.na(.data$npi), NA,
                              dplyr::coalesce(.data$is_deactivated, FALSE)),
      # FALSE and an unknown date is FALSE; TRUE and an unknown date is NA
      deactivated_by_date = .data$is_deactivated &
        .data$deactivated_on <= by_date
    ) |>
    dplyr::select("npi", "is_deactivated", "deactivated_on",
                  "deactivated_by_date")
  assertthat::assert_that(nrow(physician_rows) == length(physician_npis))
  log_step("Deactivated: ",
           hide_small(sum(physician_rows$is_deactivated, na.rm = TRUE)),
           " of ", nrow(physician_rows), "; no usable NPI: ",
           sum(is.na(physician_rows$npi)), verbose = verbose)
  physician_rows
}

#' @noRd
find_newest_report <- function(
    page_address = "https://download.cms.gov/nppes/NPI_Files.html") {
  page_text <- paste(suppressWarnings(readLines(page_address)), collapse = " ")
  report_names <- stringr::str_extract_all(
    page_text, "NPPES_Deactivated_NPI_Report_\\d{6}(_V2)?\\.zip"
  )[[1]]
  assertthat::assert_that(
    length(report_names) > 0,
    msg = paste("Stop. No report of deactivated NPIs on", page_address)
  )
  tibble::tibble(
    report_date = as.Date(stringr::str_extract(report_names, "\\d{6}"),
                          format = "%m%d%y"),
    # version 2 is the registry's current format
    is_version_2 = stringr::str_detect(report_names, "_V2"),
    address = paste0(dirname(page_address), "/", report_names)
  ) |>
    dplyr::arrange(dplyr::desc(.data$report_date),
                   dplyr::desc(.data$is_version_2)) |>
    dplyr::slice_head(n = 1)
}

#' Download the registry's report of deactivated NPIs
#'
#' The report is free and public. A report that is already in the folder is
#' kept.
#'
#' @param download_folder Folder for the report. It is made if needed.
#' @param report_address Address of the zip file. `NULL` takes the newest one on
#'   <https://download.cms.gov/nppes/NPI_Files.html>, because the registry
#'   replaces the file every month.
#' @param allowed_start The address must start with this.
#' @param verbose Logical. Log the address and the saved file's path?
#'
#' @return Path of the saved report, invisibly.
#'
#' @importFrom assertthat assert_that is.flag is.string
#' @importFrom dplyr arrange desc slice_head
#' @importFrom stringr fixed str_detect str_extract str_extract_all str_starts
#'
#' @examples
#' \dontrun{
#' december_report <- paste0("https://download.cms.gov/nppes/",
#'                           "NPPES_Deactivated_NPI_Report_121426_V2.zip")
#' # 1. Get the report, with a log
#' download_deactivation_report(
#'   download_folder = "work_private/npi_deactivated",
#'   report_address = december_report,
#'   allowed_start = "https://download.cms.gov/nppes/", verbose = TRUE
#' )
#' #> [09:00:00] Getting https://download.cms.gov/nppes/NPPES_Deact...
#' #> [09:00:05] Saved work_private/npi_deactivated/NPPES Deactivated...
#'
#' # 2. Again, quietly: the saved report is kept
#' saved_report <- download_deactivation_report(
#'   download_folder = "work_private/npi_deactivated",
#'   report_address = december_report,
#'   allowed_start = "https://download.cms.gov/nppes/", verbose = FALSE
#' )
#' tools::file_ext(saved_report)
#' #> [1] "xlsx"
#'
#' # 3. Another site is refused
#' download_deactivation_report(
#'   download_folder = tempdir(), report_address = "https://example.com/a.zip",
#'   allowed_start = "https://download.cms.gov/nppes/", verbose = TRUE
#' )
#' #> Error: Stop. The address is not on https://download.cms.gov/nppes/
#' }
#' @export
download_deactivation_report <- function(
    download_folder,
    report_address = NULL,
    allowed_start = "https://download.cms.gov/nppes/", verbose = TRUE) {
  assertthat::assert_that(
    assertthat::is.string(download_folder), assertthat::is.flag(verbose),
    is.null(report_address) || assertthat::is.string(report_address),
    assertthat::is.string(allowed_start)
  )
  find_report <- function(folder) {
    list.files(folder, pattern = "\\.(xlsx|csv)$", full.names = TRUE,
               ignore.case = TRUE)
  }
  if (length(find_report(download_folder)) == 1) {
    log_step("Kept ", find_report(download_folder), verbose = verbose)
    return(invisible(find_report(download_folder)))
  }
  if (is.null(report_address)) {
    report_address <- find_newest_report()$address
  }
  assertthat::assert_that(
    stringr::str_starts(report_address, stringr::fixed(allowed_start)),
    msg = paste("Stop. The address is not on", allowed_start)
  )
  log_step("Getting ", report_address, verbose = verbose)
  # unpacked elsewhere first, so a broken download leaves nothing behind
  unpack_folder <- tempfile("unpacked")
  dir.create(unpack_folder)
  zip_path <- tempfile(fileext = ".zip")
  on.exit(unlink(c(unpack_folder, zip_path), recursive = TRUE), add = TRUE)
  old_options <- options(timeout = max(600, getOption("timeout")))
  on.exit(options(old_options), add = TRUE)
  utils::download.file(report_address, zip_path, mode = "wb", quiet = TRUE)
  suppressWarnings(utils::unzip(zip_path, exdir = unpack_folder,
                                junkpaths = TRUE))
  assertthat::assert_that(
    length(find_report(unpack_folder)) == 1,
    msg = "Stop. The download does not hold exactly one report"
  )
  dir.create(download_folder, recursive = TRUE, showWarnings = FALSE)
  file.copy(find_report(unpack_folder), download_folder)
  saved_report <- find_report(download_folder)
  assertthat::assert_that(assertthat::is.string(saved_report))
  log_step("Saved ", saved_report, ", ", file.size(saved_report), " bytes",
           verbose = verbose)
  invisible(saved_report)
}

# ---- The sling study ----

#' @noRd
summarise_deactivated <- function(status_rows, smallest_shown = 11) {
  is_small <- function(n_doctors) n_doctors > 0 & n_doctors < smallest_shown
  hide_count <- function(n_found, n_group) {
    ifelse(!is_small(n_found) & is_small(n_group - n_found), "hidden",
           hide_small(n_found, smallest_shown))
  }
  status_rows |>
    dplyr::summarise(
      n_all = dplyr::n(),
      n_any = sum(.data$is_deactivated),
      n_early = sum(.data$deactivated_by_date, na.rm = TRUE),
      .by = "practice_status"
    ) |>
    dplyr::arrange(.data$practice_status) |>
    dplyr::transmute(
      practice_status = as.character(.data$practice_status),
      n_deactivated = hide_count(.data$n_any, .data$n_all),
      pct_deactivated = ifelse(
        .data$n_deactivated == as.character(.data$n_any),
        sprintf("%.1f", 100 * .data$n_any / .data$n_all), "hidden"
      ),
      # two counts must not give away a small number that came later
      n_deactivated_by_date = ifelse(
        !is_small(.data$n_any) & is_small(.data$n_any - .data$n_early),
        "hidden", hide_count(.data$n_early, .data$n_all)
      ),
      n_group = hide_small(.data$n_all, smallest_shown)
    )
}

#' Do generalists with no Medicare activity have a deactivated NPI?
#'
#' @param input_paths Named list as in [run_activity_analysis()].
#' @param report_path Path of the report of deactivated NPIs.
#' @param step "check" (read the report, no doctor looked up), "trial" (150
#'   generalists) or "full".
#' @param expected_counts Numbers of generalists, and of generalists with no
#'   Medicare activity in 2022 and 2023, that "full" must find first. They are
#'   the paper's own.
#' @param smallest_report The report must have at least this many rows.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return For "check", a tibble with the number of NPIs in the report and its
#'   first and last date. Otherwise a tibble with one row for each practice
#'   status, also written as `generalists/activity/npi_deactivated.csv` in
#'   `tables_folder`. `n_deactivated_by_date` counts up to December 31, 2023.
#'   Counts of 1 to 10 are hidden.
#'
#' @importFrom assertthat assert_that is.flag
#' @importFrom dplyr arrange left_join mutate n summarise transmute
#' @importFrom rlang .data
#'
#' @examples
#' \dontrun{
#' # 1. Is the report complete?
#' run_deactivation_check(
#'   input_paths = default_input_paths(), report_path = "report.xlsx",
#'   step = "check", expected_counts = c(398, 57), smallest_report = 100000,
#'   verbose = TRUE
#' )
#' # 2. Smoke test on 150 generalists
#' run_deactivation_check(
#'   input_paths = default_input_paths(), report_path = "report.xlsx",
#'   step = "trial", expected_counts = c(398, 57), smallest_report = 100000,
#'   verbose = TRUE
#' )
#' # 3. Everyone, quietly (the numbers shown are made up)
#' run_deactivation_check(
#'   input_paths = default_input_paths(), report_path = "report.xlsx",
#'   step = "full", expected_counts = c(398, 57), smallest_report = 100000,
#'   verbose = FALSE
#' )
#' #>   practice_status      n_deactivated n_deactivated_by_date n_group
#' #> 4 No Medicare activity 30            15                    57
#' }
#' @export
run_deactivation_check <- function(input_paths, report_path,
                                   step = c("check", "trial", "full"),
                                   expected_counts = c(398, 57),
                                   smallest_report = 100000, verbose = TRUE) {
  step <- match.arg(step)
  assertthat::assert_that(assertthat::is.flag(verbose),
                          length(expected_counts) == 2)
  if (step == "check") {
    report_summary <- read_deactivation_report(report_path, smallest_report,
                                               verbose = verbose) |>
      dplyr::summarise(
        n_rows = dplyr::n(),
        first_date = min(.data$deactivated_on, na.rm = TRUE),
        last_date = max(.data$deactivated_on, na.rm = TRUE)
      )
    return(log_table(report_summary, "Report", verbose))
  }

  # Phase 1: the same generalists, and the same statuses, as in the paper
  status_rows <- find_generalist_status(input_paths, step, expected_counts,
                                        verbose)

  # Phase 2: whose NPI is deactivated?
  physician_rows <- find_deactivated_npis(
    as.character(status_rows$Rndrng_NPI), report_path,
    by_date = as.Date("2023-12-31"), smallest_report, verbose
  )
  assertthat::assert_that(!anyNA(physician_rows$npi))
  deactivated_table <- status_rows |>
    dplyr::mutate(npi = as.character(.data$Rndrng_NPI)) |>
    dplyr::left_join(physician_rows, by = "npi",
                     relationship = "one-to-one") |>
    summarise_deactivated()

  # Phase 3: write group counts only
  write_aggregate(
    deactivated_table, "npi_deactivated.csv",
    file.path(input_paths$tables_folder, "generalists", "activity",
              if (step == "trial") "trial" else ""),
    verbose
  )
  log_table(deactivated_table, "Generalists with a deactivated NPI", verbose)
}
