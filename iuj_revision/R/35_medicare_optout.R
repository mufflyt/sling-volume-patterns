# Which doctors opted out of Medicare, and when? Medicare's list shows only who
# is opted out now, so the monthly lists are read together. A doctor who has
# opted out can't bill Medicare, and can still operate for other patients.

optout_labels <- c(
  open = "Still opted out", ended = "Opted out, since ended",
  again = "Opted out again after leaving", never = "Not on any list",
  unknown = "No usable NPI"
)

# ---- Reading the lists ----

#' @noRd
clean_npis <- function(any_npis) {
  npi_text <- if (is.numeric(any_npis)) {
    format(any_npis, scientific = FALSE, trim = TRUE)
  } else {
    as.character(any_npis)
  }
  npi_text <- stringr::str_remove(stringr::str_trim(npi_text), "\\.0+$")
  ifelse(stringr::str_detect(npi_text, "^[12]\\d{9}$"), npi_text,
         NA_character_)
}

#' @noRd
find_list_months <- function(list_paths) {
  # "optout_2023-04.csv" or Medicare's own "OptOut_List_May2024.csv"
  list_names <- basename(list_paths)
  numbers <- stringr::str_match(list_names, "(20\\d{2})-(0[1-9]|1[0-2])")
  words <- stringr::str_match(
    stringr::str_to_lower(list_names),
    paste0("(", paste(stringr::str_to_lower(month.name), collapse = "|"),
           ")_?(20\\d{2})")
  )
  list_months <- as.Date(dplyr::case_when(
    !is.na(numbers[, 1]) ~ paste0(numbers[, 2], "-", numbers[, 3], "-01"),
    !is.na(words[, 1]) ~ sprintf(
      "%s-%02d-01", words[, 3],
      match(words[, 2], stringr::str_to_lower(month.name))
    )
  ))
  assertthat::assert_that(
    !anyNA(list_months),
    msg = paste0("Can't tell the month of ",
                 paste(list_names[is.na(list_months)], collapse = ", "),
                 ". Name each list optout_YYYY-MM.csv")
  )
  doubled <- unique(list_months[duplicated(list_months)])
  assertthat::assert_that(
    length(doubled) == 0,
    msg = paste("Two files for",
                paste(format(doubled, "%Y-%m"), collapse = ", "))
  )
  list_months
}

#' @noRd
read_optout_dates <- function(date_text, label) {
  date_text <- dplyr::na_if(stringr::str_trim(date_text), "")
  read_dates <- dplyr::coalesce(
    as.Date(date_text, format = "%m/%d/%Y"),
    as.Date(date_text, format = "%Y-%m-%d")
  )
  n_unread <- sum(is.na(read_dates) & !is.na(date_text))
  assertthat::assert_that(
    n_unread == 0,
    msg = paste0("Stop. ", n_unread, " dates in ", label, " can't be read.")
  )
  read_dates
}

#' @noRd
read_optout_list <- function(list_path, list_month, max_unusable_pct = 5,
                             verbose = TRUE) {
  listed_rows <- readr::read_csv(
    list_path, show_col_types = FALSE, progress = FALSE,
    col_types = readr::cols(.default = readr::col_character())
  ) |>
    suppressWarnings()
  # headings change between lists: "npi", "NPI", "Opt_Out_Effective_Date"
  names(listed_rows) <- names(listed_rows) |>
    stringr::str_to_lower() |>
    stringr::str_remove_all("[^a-z]")
  wanted <- c(npi = "npi", start_on = "optouteffectivedate",
              end_on = "optoutenddate")
  absent <- setdiff(wanted, names(listed_rows))
  assertthat::assert_that(
    length(absent) == 0, nrow(listed_rows) > 0,
    msg = paste0("Stop. ", basename(list_path), " lacks: ",
                 paste(absent, collapse = ", "),
                 ". It may be a web page or an empty download.")
  )
  one_list <- listed_rows |>
    dplyr::select(dplyr::all_of(wanted)) |>
    dplyr::mutate(npi = clean_npis(.data$npi))
  n_unusable <- sum(is.na(one_list$npi))
  assertthat::assert_that(
    100 * n_unusable / nrow(one_list) <= max_unusable_pct,
    msg = paste0("Stop. ", n_unusable, " of ", nrow(one_list), " rows have ",
                 "no usable NPI in ", basename(list_path))
  )
  tidy_list <- one_list |>
    dplyr::filter(!is.na(.data$npi)) |>
    dplyr::mutate(
      start_on = read_optout_dates(.data$start_on, basename(list_path)),
      end_on = read_optout_dates(.data$end_on, basename(list_path)),
      list_month = .env$list_month
    )
  # no start date: the doctor was opted out by the month of this list
  n_undated <- sum(is.na(tidy_list$start_on))
  tidy_list <- tidy_list |>
    dplyr::mutate(start_on = dplyr::coalesce(.data$start_on,
                                             .data$list_month)) |>
    dplyr::distinct()
  log_step(format(list_month, "%Y-%m"), ": ", nrow(listed_rows), " rows, ",
           nrow(tidy_list), " kept, ", n_unusable, " without a usable NPI, ",
           n_undated, " without a start date", verbose = verbose)
  tidy_list
}

#' @noRd
check_list_sizes <- function(list_sizes, max_drop_pct = 10,
                             smallest_checked = 100) {
  # a cut-off download would look like many doctors coming back at once
  shrunk <- list_sizes |>
    dplyr::arrange(.data$list_month) |>
    dplyr::mutate(before = dplyr::lag(.data$n_rows),
                  drop_pct = 100 * (1 - .data$n_rows / .data$before)) |>
    dplyr::filter(.data$before >= smallest_checked,
                  .data$drop_pct > max_drop_pct)
  assertthat::assert_that(
    nrow(shrunk) == 0,
    msg = paste0("Stop. The list for ",
                 paste(format(shrunk$list_month, "%Y-%m"), collapse = ", "),
                 " is ", paste0(round(shrunk$drop_pct), "%", collapse = ", "),
                 " smaller than the list before. Download it again.")
  )
  invisible(list_sizes)
}

#' @noRd
read_optout_lists <- function(optout_folder, verbose = TRUE) {
  list_paths <- if (length(optout_folder) == 1 && dir.exists(optout_folder)) {
    list.files(optout_folder, pattern = "\\.csv$", full.names = TRUE,
               ignore.case = TRUE)
  } else {
    optout_folder[file.exists(optout_folder)]
  }
  assertthat::assert_that(
    length(list_paths) > 0,
    msg = paste("No opt-out lists found in",
                paste(optout_folder, collapse = ", "))
  )
  list_months <- find_list_months(list_paths)
  by_month <- order(list_months)
  list_paths <- list_paths[by_month]
  list_months <- list_months[by_month]
  listed_rows <- purrr::map(seq_along(list_paths), function(position) {
    read_optout_list(list_paths[position], list_months[position],
                     verbose = verbose)
  }) |>
    dplyr::bind_rows()
  check_list_sizes(dplyr::count(listed_rows, .data$list_month,
                                name = "n_rows"))
  every_month <- seq(min(list_months), max(list_months), by = "month")
  log_step("Read ", length(list_paths), " monthly lists, ",
           format(min(list_months), "%Y-%m"), " to ",
           format(max(list_months), "%Y-%m"), "; months without a list: ",
           if (all(every_month %in% list_months)) "none" else paste(
             format(every_month[!every_month %in% list_months], "%Y-%m"),
             collapse = ", "
           ), verbose = verbose)
  listed_rows
}

# ---- From lists to opt-outs ----

#' @noRd
newest_end_date <- function(end_dates, list_months) {
  end_dates <- end_dates[list_months == max(list_months)]
  # a listing without an end date is open
  if (anyNA(end_dates)) as.Date(NA) else max(end_dates)
}

#' @noRd
build_optout_periods <- function(listed_rows, list_months,
                                 same_period_days = 31) {
  assertthat::assert_that(all(listed_rows$list_month %in% list_months))
  if (nrow(listed_rows) == 0) {
    return(tibble::tibble(
      npi = character(0), period = integer(0), start_on = as.Date(character(0)),
      ended_by = as.Date(character(0))
    ))
  }
  listed_rows |>
    dplyr::summarise(
      # Medicare renews by itself, so the newest end date is the one to use
      end_on = newest_end_date(.data$end_on, .data$list_month),
      last_listed = max(.data$list_month),
      .by = c("npi", "start_on")
    ) |>
    dplyr::mutate(
      next_list = list_months[match(.data$last_listed, list_months) + 1],
      ended_by = dplyr::case_when(
        # on the newest list and not run out
        is.na(.data$next_list) &
          (is.na(.data$end_on) | .data$end_on >= .data$last_listed) ~
          as.Date(NA),
        TRUE ~ pmin(.data$end_on, .data$next_list, na.rm = TRUE)
      ),
      # an open period reaches past every date
      reach = dplyr::coalesce(.data$ended_by, as.Date("9999-12-31"))
    ) |>
    dplyr::arrange(.data$npi, .data$start_on) |>
    dplyr::mutate(
      reach_before = dplyr::lag(
        as.Date(cummax(as.numeric(.data$reach)), origin = "1970-01-01")
      ),
      period = cumsum(dplyr::coalesce(
        .data$start_on > .data$reach_before + same_period_days, TRUE
      )),
      .by = "npi"
    ) |>
    dplyr::summarise(
      start_on = min(.data$start_on),
      ended_by = if (anyNA(.data$ended_by)) as.Date(NA) else
        max(.data$ended_by),
      .by = c("npi", "period")
    )
}

#' @noRd
describe_optouts <- function(optout_periods, window_start, window_end) {
  if (nrow(optout_periods) == 0) {
    return(tibble::tibble(
      npi = character(0), opted_out_in_window = logical(0),
      first_opted_out_on = as.Date(character(0)),
      latest_opted_out_on = as.Date(character(0)),
      ended_by = as.Date(character(0)), n_periods = integer(0),
      optout_status = character(0)
    ))
  }
  optout_periods |>
    dplyr::arrange(.data$npi, .data$start_on) |>
    dplyr::summarise(
      # first, because ended_by is replaced further down
      opted_out_in_window = any(
        .data$start_on <= window_end &
          (is.na(.data$ended_by) | .data$ended_by >= window_start)
      ),
      first_opted_out_on = min(.data$start_on),
      latest_opted_out_on = max(.data$start_on),
      ended_by = dplyr::last(.data$ended_by),
      n_periods = dplyr::n(),
      .by = "npi"
    ) |>
    dplyr::mutate(optout_status = dplyr::case_when(
      !is.na(.data$ended_by) ~ optout_labels[["ended"]],
      .data$n_periods > 1 ~ optout_labels[["again"]],
      TRUE ~ optout_labels[["open"]]
    ))
}

#' Find which doctors opted out of Medicare, and when
#'
#' Medicare's opt-out list shows only the doctors who are opted out on the day
#' it is made. This reads several monthly lists together, so it also finds
#' doctors who opted out and later came back.
#'
#' @param physician_npis Character or numeric vector of 10-digit National
#'   Provider Identifiers. Repeats are allowed. A missing or unusable number
#'   gets the status "No usable NPI", never "Not on any list".
#' @param optout_folder Folder with Medicare's monthly lists as CSV files, or
#'   the paths of the files. One list is enough for a first look. Each name
#'   must hold the month and year, such as `optout_2023-04.csv` or
#'   `OptOut_May2024.csv`. [download_optout_lists()] names them this way.
#' @param window_start,window_end Dates. The first and last day of the period
#'   that `opted_out_in_window` is about.
#' @param verbose Logical. Log inputs, steps and counts to the console? No
#'   doctor's number is ever logged.
#'
#' @return Tibble with one row for each element of `physician_npis`, in the same
#'   order:
#' * `npi`: the number that was looked up.
#' * `optout_status`: "Still opted out", "Opted out, since ended", "Opted out
#'   again after leaving", "Not on any list" or "No usable NPI".
#' * `first_opted_out_on`, `latest_opted_out_on`: when the first and the latest
#'   opt-out took effect.
#' * `ended_by`: the latest day on which the last opt-out can have ended. Lists
#'   are monthly, so it may have ended up to a month earlier. Missing if it is
#'   still open.
#' * `n_periods`: number of separate opt-outs.
#' * `opted_out_in_window`: opted out on any day of the window?
#'
#' An opt-out that ended before the oldest list can't be seen.
#'
#' @importFrom assertthat assert_that
#' @importFrom dplyr arrange bind_rows case_when coalesce count distinct filter
#'   lag last left_join mutate select summarise
#' @importFrom purrr map
#' @importFrom readr read_csv cols col_character
#' @importFrom rlang .data .env
#' @importFrom stringr str_detect str_match str_remove str_to_lower str_trim
#' @importFrom tibble tibble
#'
#' @examples
#' # Three made-up monthly lists
#' list_folder <- file.path(tempdir(), "optout_example")
#' dir.create(list_folder, showWarnings = FALSE)
#' write_list <- function(month, npi, start, end) {
#'   readr::write_csv(
#'     tibble::tibble(npi = npi, `Optout Effective Date` = start,
#'                    `Optout End Date` = end),
#'     file.path(list_folder, paste0("optout_", month, ".csv"))
#'   )
#' }
#' write_list("2023-04", c("1000000001", "1000000002"),
#'            c("03/10/2015", "07/01/2019"), c("03/10/2025", "07/01/2023"))
#' write_list("2023-05", "1000000001", "03/10/2015", "03/10/2025")
#' write_list("2023-06", c("1000000001", "1000000002"),
#'            c("03/10/2015", "06/20/2023"), c("03/10/2025", "06/20/2025"))
#'
#' # 1. Who was opted out in 2022 or 2023?
#' find_medicare_optouts(
#'   physician_npis = c("1000000001", "1000000002", "1000000003"),
#'   optout_folder = list_folder,
#'   window_start = as.Date("2022-01-01"),
#'   window_end = as.Date("2023-12-31"),
#'   verbose = FALSE
#' ) |>
#'   dplyr::select("npi", "optout_status", "n_periods", "opted_out_in_window")
#' #> # A tibble: 3 x 4
#' #>   npi        optout_status                 n_periods opted_out_in_window
#' #>   <chr>      <chr>                             <int> <lgl>
#' #> 1 1000000001 Still opted out                       1 TRUE
#' #> 2 1000000002 Opted out again after leaving         2 TRUE
#' #> 3 1000000003 Not on any list                       0 FALSE
#'
#' # 2. An earlier window, one list only, numbers instead of text
#' find_medicare_optouts(
#'   physician_npis = c(1000000001, 1000000002),
#'   optout_folder = file.path(list_folder, "optout_2023-04.csv"),
#'   window_start = as.Date("2016-01-01"),
#'   window_end = as.Date("2016-12-31"),
#'   verbose = FALSE
#' ) |>
#'   dplyr::select("npi", "first_opted_out_on", "opted_out_in_window")
#' #> # A tibble: 2 x 3
#' #>   npi        first_opted_out_on opted_out_in_window
#' #>   <chr>      <date>             <lgl>
#' #> 1 1000000001 2015-03-10         TRUE
#' #> 2 1000000002 2019-07-01         FALSE
#'
#' # 3. A missing number, with every step logged to the console
#' find_medicare_optouts(
#'   physician_npis = c("1000000002", NA),
#'   optout_folder = list_folder,
#'   window_start = as.Date("2023-05-15"),
#'   window_end = as.Date("2023-06-01"),
#'   verbose = TRUE
#' ) |>
#'   dplyr::select("npi", "optout_status", "opted_out_in_window")
#' #> [09:00:00] Looking up 2 doctors, window 2023-05-15 to 2023-06-01
#' #> [09:00:00] 2023-04: 2 rows, 2 kept, 0 without a usable NPI, ...
#' #> # A tibble: 2 x 3
#' #>   npi        optout_status                 opted_out_in_window
#' #>   <chr>      <chr>                         <lgl>
#' #> 1 1000000002 Opted out again after leaving FALSE
#' #> 2 NA         No usable NPI                 NA
#' @export
find_medicare_optouts <- function(physician_npis, optout_folder,
                                  window_start = as.Date("2022-01-01"),
                                  window_end = as.Date("2023-12-31"),
                                  verbose = TRUE) {
  assertthat::assert_that(assertthat::is.flag(verbose),
                          assertthat::noNA(verbose))
  assertthat::assert_that(
    is.character(physician_npis) || is.numeric(physician_npis),
    length(physician_npis) > 0, msg = "Give at least one NPI"
  )
  assertthat::assert_that(
    assertthat::is.date(window_start), assertthat::is.date(window_end),
    length(window_start) == 1, length(window_end) == 1,
    isTRUE(window_start <= window_end),
    msg = "The window must be two dates, the first one first"
  )
  log_step("Looking up ", length(physician_npis), " doctors, window ",
           window_start, " to ", window_end, verbose = verbose)

  listed_rows <- read_optout_lists(optout_folder, verbose)
  list_months <- sort(unique(listed_rows$list_month))
  if (list_months[1] > window_start) {
    log_step("Opt-outs that ended before ", format(list_months[1], "%Y-%m"),
             " can't be seen", verbose = verbose)
  }
  usable_npis <- clean_npis(physician_npis)
  found_optouts <- listed_rows |>
    dplyr::filter(.data$npi %in% usable_npis) |>
    build_optout_periods(list_months) |>
    describe_optouts(window_start, window_end)

  physician_optouts <- tibble::tibble(npi = usable_npis) |>
    dplyr::left_join(found_optouts, by = "npi", na_matches = "never",
                     relationship = "many-to-one") |>
    dplyr::mutate(
      optout_status = dplyr::case_when(
        is.na(.data$npi) ~ optout_labels[["unknown"]],
        is.na(.data$optout_status) ~ optout_labels[["never"]],
        TRUE ~ .data$optout_status
      ),
      n_periods = ifelse(is.na(.data$npi), NA_integer_,
                         dplyr::coalesce(.data$n_periods, 0L)),
      opted_out_in_window = ifelse(
        is.na(.data$npi), NA,
        dplyr::coalesce(.data$opted_out_in_window, FALSE)
      )
    ) |>
    dplyr::select("npi", "optout_status", "first_opted_out_on",
                  "latest_opted_out_on", "ended_by", "n_periods",
                  "opted_out_in_window")
  assertthat::assert_that(nrow(physician_optouts) == length(physician_npis))
  log_step("On a list: ", sum(physician_optouts$n_periods > 0, na.rm = TRUE),
           "; opted out in the window: ",
           sum(physician_optouts$opted_out_in_window, na.rm = TRUE),
           "; no usable NPI: ", sum(is.na(usable_npis)), verbose = verbose)
  physician_optouts
}

# ---- Getting the lists ----

#' @noRd
read_list_addresses <- function(address_file, allowed_start) {
  assertthat::assert_that(assertthat::is.string(address_file),
                          file.exists(address_file))
  list_addresses <- readr::read_csv(address_file, show_col_types = FALSE,
                                    col_types = "cc") |>
    dplyr::arrange(.data$list_month)
  assertthat::assert_that(
    nrow(list_addresses) > 0,
    all(stringr::str_detect(list_addresses$list_month, "^20\\d{2}-\\d{2}$")),
    !anyDuplicated(list_addresses$list_month),
    msg = "Each address needs its own month, written YYYY-MM"
  )
  assertthat::assert_that(
    all(stringr::str_starts(list_addresses$url,
                            stringr::fixed(allowed_start))),
    msg = paste("Stop. A list's address is not on", allowed_start)
  )
  list_addresses
}

#' @noRd
fetch_one_list <- function(address, list_month, download_folder, verbose) {
  list_path <- file.path(download_folder,
                         paste0("optout_", list_month, ".csv"))
  if (file.exists(list_path)) {
    log_step("Kept ", list_path, verbose = verbose)
    return(list_path)
  }
  # a broken download, or a web page, never gets the final name
  part_path <- paste0(list_path, ".part")
  on.exit(suppressWarnings(file.remove(part_path)), add = TRUE)
  problem <- tryCatch({
    suppressWarnings(
      utils::download.file(address, part_path, mode = "wb", quiet = TRUE)
    )
    heading <- readLines(part_path, n = 1, warn = FALSE)
    if (any(stringr::str_detect(heading, stringr::regex("\\bnpi\\b", TRUE)))) {
      NA_character_
    } else {
      "it is not a list of doctors"
    }
  }, error = function(failure) conditionMessage(failure))
  if (!is.na(problem)) {
    log_step("Not saved, ", list_month, ": ", problem, verbose = verbose)
    return(NA_character_)
  }
  file.rename(part_path, list_path)
  log_step("Saved ", list_path, ", ", file.size(list_path), " bytes",
           verbose = verbose)
  list_path
}

#' Download Medicare's monthly opt-out lists
#'
#' The lists are free and public. They hold doctors' names, so the folder should
#' stay on the computer. Opting out lasts two years at a time, so a month
#' without a list hides very little. The first list matters most: an opt-out
#' that ended before it can't be seen.
#'
#' @param download_folder Folder for the lists. It is made if needed. A list
#'   that is already there is kept.
#' @param address_file CSV file with the columns `list_month` (YYYY-MM) and
#'   `url`, one row for each list.
#' @param allowed_start Every list's address must start with this.
#' @param most_missing Largest number of lists that may fail. The first list
#'   may not.
#' @param verbose Logical. Log each file and its path to the console?
#'
#' @return Paths of the saved lists, oldest first, named `optout_YYYY-MM.csv`,
#'   invisibly.
#'
#' @importFrom assertthat assert_that is.flag is.number is.string
#' @importFrom dplyr arrange
#' @importFrom purrr map2_chr
#' @importFrom readr read_csv
#' @importFrom stringr fixed regex str_detect str_starts
#'
#' @examples
#' \dontrun{
#' # 1. Every list from Medicare, with a log
#' download_optout_lists(
#'   download_folder = "work_private/optout_lists",
#'   address_file = "inputs/optout_list_addresses.csv",
#'   allowed_start = "https://data.cms.gov/", most_missing = 3, verbose = TRUE
#' )
#' #> [09:00:00] Getting 36 opt-out lists, 2023-04 to 2026-03
#' #> [09:00:04] Saved work_private/optout_lists/optout_2023-04.csv, ...
#' #> [09:02:10] 36 of 36 lists are in work_private/optout_lists
#'
#' # 2. The same, quietly. Lists already saved are kept
#' saved_lists <- download_optout_lists(
#'   download_folder = "work_private/optout_lists",
#'   address_file = "inputs/optout_list_addresses.csv",
#'   allowed_start = "https://data.cms.gov/", most_missing = 3, verbose = FALSE
#' )
#' basename(saved_lists)[1]
#' #> [1] "optout_2023-04.csv"
#'
#' # 3. Strict: stop if any list is missing
#' download_optout_lists(
#'   download_folder = tempdir(),
#'   address_file = "inputs/optout_list_addresses.csv",
#'   allowed_start = "https://data.cms.gov/", most_missing = 0, verbose = TRUE
#' )
#' #> Error: Stop. 1 of 36 lists could not be saved (2024-05)
#' }
#' @export
download_optout_lists <- function(
    download_folder,
    address_file = file.path("inputs", "optout_list_addresses.csv"),
    allowed_start = "https://data.cms.gov/", most_missing = 3,
    verbose = TRUE) {
  assertthat::assert_that(
    assertthat::is.string(download_folder),
    assertthat::is.string(allowed_start), assertthat::is.flag(verbose),
    assertthat::is.number(most_missing), most_missing >= 0
  )
  list_addresses <- read_list_addresses(address_file, allowed_start)
  n_lists <- nrow(list_addresses)
  log_step("Getting ", n_lists, " opt-out lists, ",
           list_addresses$list_month[1], " to ",
           list_addresses$list_month[n_lists], verbose = verbose)
  dir.create(download_folder, recursive = TRUE, showWarnings = FALSE)
  old_options <- options(timeout = max(300, getOption("timeout")))
  on.exit(options(old_options), add = TRUE)
  list_paths <- purrr::map2_chr(
    list_addresses$url, list_addresses$list_month, fetch_one_list,
    download_folder = download_folder, verbose = verbose
  )
  missing_months <- list_addresses$list_month[is.na(list_paths)]
  if (length(missing_months) > 0) {
    log_step("No list for: ", paste(missing_months, collapse = ", "),
             verbose = verbose)
  }
  assertthat::assert_that(
    !is.na(list_paths[1]),
    msg = "Stop. The first list could not be saved, and it matters most"
  )
  assertthat::assert_that(
    length(missing_months) <= most_missing,
    msg = paste0("Stop. ", length(missing_months), " of ", n_lists,
                 " lists could not be saved (",
                 paste(missing_months, collapse = ", "), ")")
  )
  log_step(sum(!is.na(list_paths)), " of ", n_lists, " lists are in ",
           download_folder, verbose = verbose)
  invisible(list_paths[!is.na(list_paths)])
}

# ---- The sling study ----

#' @noRd
summarise_optouts <- function(status_rows, smallest_shown = 11) {
  # a count is hidden too if the doctors left over would be a small group
  hide_count <- function(n_found, n_group) {
    dplyr::case_when(
      n_found > 0 & n_found < smallest_shown ~ paste0("<", smallest_shown),
      n_group - n_found > 0 & n_group - n_found < smallest_shown ~ "hidden",
      TRUE ~ as.character(n_found)
    )
  }
  status_rows |>
    dplyr::summarise(
      n_group = dplyr::n(),
      n_window = sum(.data$opted_out_in_window),
      n_ever = sum(.data$n_periods > 0),
      .by = "practice_status"
    ) |>
    dplyr::arrange(.data$practice_status) |>
    dplyr::transmute(
      practice_status = as.character(.data$practice_status),
      n_opted_out_in_window = hide_count(.data$n_window, .data$n_group),
      pct_opted_out_in_window = ifelse(
        .data$n_opted_out_in_window == as.character(.data$n_window),
        sprintf("%.1f", 100 * .data$n_window / .data$n_group), "hidden"
      ),
      n_opted_out_ever = hide_count(.data$n_ever, .data$n_group),
      n_group = ifelse(.data$n_group < smallest_shown,
                       paste0("<", smallest_shown),
                       as.character(.data$n_group))
    )
}

#' @noRd
find_generalist_status <- function(input_paths, step, expected_counts,
                                   verbose = TRUE) {
  outcome_rows <- build_generalist_cohort(input_paths, verbose)$outcome_rows
  if (step == "trial") {
    outcome_rows <- dplyr::slice_head(outcome_rows, n = 150)
  }
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  activity <- read_medicare_activity(connection, outcome_rows$Rndrng_NPI,
                                     2013:2023, verbose)
  status_rows <- classify_practice(outcome_rows, activity, 2022:2023, verbose)
  found_counts <- c(
    nrow(status_rows), sum(status_rows$practice_status == status_levels[4])
  )
  if (step == "full") {
    assertthat::assert_that(
      all(found_counts == expected_counts),
      msg = paste0("Stop. Found ", found_counts[1], " generalists, ",
                   found_counts[2], " with no Medicare activity. The paper ",
                   "has ", expected_counts[1], " and ", expected_counts[2],
                   ".")
    )
  }
  status_rows
}

#' Did generalists with no Medicare activity opt out?
#'
#' @param input_paths Named list as in [run_activity_analysis()].
#' @param optout_folder Folder with Medicare's monthly opt-out lists.
#' @param step "check" (read the lists, no doctor looked up), "trial" (150
#'   generalists) or "full".
#' @param expected_counts Numbers of generalists, and of generalists with no
#'   Medicare activity in 2022 and 2023, that "full" must find first. They are
#'   the paper's own.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return For "check", a tibble with the rows in each list. Otherwise a tibble
#'   with one row for each practice status, also written as
#'   `generalists/activity/opted_out.csv` in `tables_folder`. Counts of 1 to 10
#'   are hidden.
#'
#' @importFrom assertthat assert_that
#' @importFrom DBI dbDisconnect
#' @importFrom dplyr count left_join slice_head
#'
#' @examples
#' \dontrun{
#' # 1. Are the lists complete?
#' run_optout_check(
#'   input_paths = default_input_paths(), optout_folder = "optout_lists",
#'   step = "check", expected_counts = c(398, 57), verbose = TRUE
#' )
#' #> [09:00:09] Read 36 monthly lists, 2023-04 to 2026-03; ...
#' # 2. Smoke test on 150 generalists
#' run_optout_check(
#'   input_paths = default_input_paths(), optout_folder = "optout_lists",
#'   step = "trial", expected_counts = c(398, 57), verbose = TRUE
#' )
#' # 3. Everyone, quietly (the numbers shown are made up)
#' run_optout_check(
#'   input_paths = default_input_paths(), optout_folder = "optout_lists",
#'   step = "full", expected_counts = c(398, 57), verbose = FALSE
#' )
#' #>   practice_status      n_opted_out_in_window n_group
#' #> 4 No Medicare activity 20                    57
#' }
#' @export
run_optout_check <- function(input_paths, optout_folder,
                             step = c("check", "trial", "full"),
                             expected_counts = c(398, 57), verbose = TRUE) {
  step <- match.arg(step)
  assertthat::assert_that(assertthat::is.flag(verbose),
                          length(expected_counts) == 2)
  if (step == "check") {
    list_sizes <- read_optout_lists(optout_folder, verbose) |>
      dplyr::count(.data$list_month, name = "n_rows")
    return(log_table(list_sizes, "Lists", verbose))
  }

  # Phase 1: the same generalists, and the same statuses, as in the paper
  status_rows <- find_generalist_status(input_paths, step, expected_counts,
                                        verbose)

  # Phase 2: who opted out?
  physician_optouts <- find_medicare_optouts(
    as.character(status_rows$Rndrng_NPI), optout_folder,
    as.Date("2022-01-01"), as.Date("2023-12-31"), verbose
  )
  assertthat::assert_that(!anyDuplicated(physician_optouts$npi),
                          !anyNA(physician_optouts$npi))
  optout_table <- status_rows |>
    dplyr::mutate(npi = as.character(.data$Rndrng_NPI)) |>
    dplyr::left_join(physician_optouts, by = "npi",
                     relationship = "one-to-one") |>
    summarise_optouts()

  # Phase 3: write group counts only
  write_aggregate(
    optout_table, "opted_out.csv",
    file.path(input_paths$tables_folder, "generalists", "activity",
              if (step == "trial") "trial" else ""),
    verbose
  )
  log_table(optout_table, "Generalists who opted out", verbose)
}
