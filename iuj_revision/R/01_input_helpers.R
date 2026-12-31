# Input readers and shared checks for the sling revision analysis.

#' @noRd
urps_specialties <- c("URPS (OB/GYN)", "URPS (urology)")

#' @noRd
log_step <- function(..., verbose = TRUE) {
  if (isTRUE(verbose)) {
    message("[", format(Sys.time(), "%H:%M:%S"), "] ", ...)
  }
  invisible(NULL)
}

#' @noRd
log_table <- function(table_rows, label, verbose = TRUE) {
  if (isTRUE(verbose)) {
    log_step(label, ": ", nrow(table_rows), " rows x ", ncol(table_rows),
             " columns", verbose = verbose)
    message(paste(utils::capture.output(
      print(as.data.frame(table_rows), row.names = FALSE, digits = 5)
    ), collapse = "\n"))
  }
  invisible(table_rows)
}

#' @noRd
check_table <- function(table_rows, required_columns, key_columns, label) {
  assertthat::assert_that(is.data.frame(table_rows))
  assertthat::assert_that(
    nrow(table_rows) > 0, msg = paste0(label, " has no rows.")
  )
  absent_columns <- setdiff(required_columns, names(table_rows))
  assertthat::assert_that(
    length(absent_columns) == 0,
    msg = paste0(label, " lacks: ", paste(absent_columns, collapse = ", "))
  )
  n_missing <- table_rows |>
    dplyr::select(dplyr::all_of(required_columns)) |>
    dplyr::filter(dplyr::if_any(dplyr::everything(), is.na)) |>
    nrow()
  assertthat::assert_that(
    n_missing == 0,
    msg = paste0(label, " has ", n_missing, " rows with missing values.")
  )
  n_repeated <- table_rows |>
    dplyr::count(dplyr::across(dplyr::all_of(key_columns))) |>
    dplyr::filter(.data$n > 1) |>
    nrow()
  assertthat::assert_that(
    n_repeated == 0,
    msg = paste0(label, " has duplicate rows for ",
                 paste(key_columns, collapse = " + "), ".")
  )
  invisible(TRUE)
}

#' @noRd
check_verbose <- function(verbose) {
  assertthat::assert_that(assertthat::is.flag(verbose), !is.na(verbose))
}

#' @noRd
read_annual_specialty_volume <- function(file_path, verbose = TRUE) {
  assertthat::assert_that(file.exists(file_path))
  log_step("Reading ", file_path, verbose = verbose)
  specialty_volume <- readr::read_csv(
    file_path, col_types = readr::cols(.default = readr::col_character())
  ) |>
    dplyr::transmute(
      year = as.integer(.data$Year),
      specialty = stringr::str_squish(.data$Specialty),
      n_services = readr::parse_number(.data$`Total slings`),
      n_surgeons = readr::parse_number(.data$`N providers`)
    )
  check_table(specialty_volume,
              c("year", "specialty", "n_services", "n_surgeons"),
              c("year", "specialty"), "Annual specialty volume")
  log_step("Annual specialty volume: ", nrow(specialty_volume), " rows, ",
           sum(specialty_volume$n_services), " services", verbose = verbose)
  specialty_volume
}

#' @noRd
read_annual_concentration <- function(file_path, verbose = TRUE) {
  assertthat::assert_that(file.exists(file_path))
  log_step("Reading ", file_path, verbose = verbose)
  concentration <- readr::read_csv(
    file_path, col_types = readr::cols(.default = readr::col_character())
  ) |>
    dplyr::rename(median_iqr = dplyr::starts_with("Median")) |>
    dplyr::filter(.data$Specialty == "All") |>
    dplyr::transmute(
      year = as.integer(.data$Year),
      n_surgeons = readr::parse_number(.data$`N surgeons`),
      n_services = readr::parse_number(.data$`N procedures`),
      median_iqr = .data$median_iqr,
      gini = readr::parse_number(.data$Gini),
      hhi = readr::parse_number(.data$HHI),
      top_20_pct = readr::parse_number(.data$`Top 20%`),
      effective_surgeons = 10000 / .data$hhi,
      services_per_surgeon = .data$n_services / .data$n_surgeons
    )
  check_table(concentration, c("year", "gini", "hhi"), "year",
              "Annual concentration")
  log_step("Annual concentration: ", nrow(concentration), " years",
           verbose = verbose)
  concentration
}
