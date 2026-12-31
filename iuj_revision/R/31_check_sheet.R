# One sheet for a person: the surgeons whose page names a urogynecology
# certificate though the paper counts them as general, and those on whom the two
# AI reviewers differ. It holds names, so it stays on this computer.

check_sheet_names <- c(excel = "Check sheet for a person.xlsx",
                       plain = "Check sheet for a person.csv")
ledger_columns_needed <- c(
  "case", "candidate", "surgeon_names", "surgeon_places", "surgeon_degree",
  "surgeon_graduated", "listed_name", "listed_city", "listed_state",
  "listed_degree", "listed_obgyn_board_year", "what_the_pages_say",
  "source_addresses", "read_on", "discrepancies"
)
check_answers <- list(
  same_person = c("Yes", "No", "Can't tell"),
  certificate = c("Urogynecology", "General only", "Not shown")
)

#' @noRd
flag_check_cases <- function(ledger) {
  has_kind <- function(kind) {
    stringr::str_detect(dplyr::coalesce(ledger$discrepancies, ""),
                        stringr::fixed(discrepancy_kinds[[kind]]))
  }
  dplyr::mutate(ledger, is_certificate = has_kind("urogyn_shown"),
                is_disagreement = has_kind("reviewers"))
}

#' @noRd
pick_check_cases <- function(ledger) {
  flag_check_cases(ledger) |>
    dplyr::filter(.data$is_certificate | .data$is_disagreement)
}

#' @noRd
count_check_cases <- function(ledger) {
  pick_check_cases(ledger) |>
    dplyr::distinct(.data$case, .data$is_certificate, .data$is_disagreement) |>
    dplyr::summarise(
      n_certificate = sum(.data$is_certificate),
      n_reviewers_differ = sum(.data$is_disagreement),
      n_in_both = sum(.data$is_certificate & .data$is_disagreement),
      n_cases = dplyr::n()
    )
}

#' @noRd
order_check_cases <- function(ledger, seed = 57288) {
  # mixed, so the order doesn't say which kind of case it is
  picked <- pick_check_cases(ledger)
  case_numbers <- sort(unique(picked$case))
  set.seed(seed)
  mixed_order <- case_numbers[sample.int(length(case_numbers))]
  picked |>
    dplyr::mutate(surgeon_number = match(.data$case, mixed_order)) |>
    dplyr::arrange(.data$surgeon_number, .data$candidate)
}

#' @noRd
make_person_sheet <- function(ledger, seed = 57288) {
  order_check_cases(ledger, seed) |>
    dplyr::transmute(
      Surgeon = .data$surgeon_number, `Possible match` = .data$candidate,
      `Name in Medicare's files` = .data$surgeon_names,
      `Places in Medicare's files` = .data$surgeon_places,
      `Degree in Medicare's files` = .data$surgeon_degree,
      `Graduated` = .data$surgeon_graduated,
      `Name on the board's list` = .data$listed_name,
      `City on the board's list` = .data$listed_city,
      `State on the board's list` = .data$listed_state,
      `Degree on the board's list` = .data$listed_degree,
      `First OB/GYN certificate` = .data$listed_obgyn_board_year,
      `What the saved pages say` = .data$what_the_pages_say,
      `Page addresses` = .data$source_addresses,
      `Pages read on` = .data$read_on,
      `Same person?` = NA_character_,
      `Certificate the page names` = NA_character_,
      `Year of the urogynecology certificate` = NA_character_,
      `Page you used` = NA_character_, `Checked by` = NA_character_,
      `Checked on` = NA_character_, `Notes` = NA_character_
    )
}

#' @noRd
explain_check_sheet <- function() {
  tibble::tibble(`How to fill this in` = c(
    "Each row sets one Medicare surgeon beside one person on the board's list. A surgeon with several possible matches has several rows.",
    "Fill in the yellow columns only. Judge from the surgeon's hospital, practice or university page, not from a directory that copies others.",
    "Same person? Say Yes only if the page agrees on the place and at least one other fact, such as a middle name or a training year.",
    "Can't tell is a proper answer. It doesn't mean the match is wrong.",
    "Certificate the page names: choose Urogynecology only if the page names that certificate. Practicing urogynecology isn't enough.",
    "If the page gives the year of the urogynecology certificate, add it.",
    "The sheet doesn't say why a surgeon is here or what was decided before, so that your answer is your own.",
    "It holds names. Please keep it on this computer."
  ))
}

#' @noRd
save_person_workbook <- function(person_sheet, sheet_path) {
  answer_columns <- which(names(person_sheet) == "Same person?"):
    ncol(person_sheet)
  sheet_rows <- seq_len(nrow(person_sheet)) + 1
  workbook <- openxlsx::createWorkbook()
  openxlsx::addWorksheet(workbook, "Read first")
  openxlsx::writeData(workbook, "Read first", explain_check_sheet())
  openxlsx::setColWidths(workbook, "Read first", 1, 110)
  openxlsx::addStyle(workbook, "Read first",
                     openxlsx::createStyle(wrapText = TRUE), 2:9, 1)
  openxlsx::addWorksheet(workbook, "Check these")
  openxlsx::writeData(workbook, "Check these", person_sheet)
  openxlsx::freezePane(workbook, "Check these", firstActiveRow = 2,
                       firstActiveCol = 4)
  openxlsx::addStyle(
    workbook, "Check these",
    openxlsx::createStyle(wrapText = TRUE, valign = "top"), sheet_rows,
    seq_along(person_sheet), gridExpand = TRUE
  )
  openxlsx::addStyle(
    workbook, "Check these",
    openxlsx::createStyle(textDecoration = "bold", wrapText = TRUE), 1,
    seq_along(person_sheet)
  )
  openxlsx::addStyle(
    workbook, "Check these", openxlsx::createStyle(fgFill = "#FFF6CC"),
    c(1, sheet_rows), answer_columns, gridExpand = TRUE, stack = TRUE
  )
  openxlsx::setColWidths(workbook, "Check these", seq_along(person_sheet), 18)
  openxlsx::setColWidths(
    workbook, "Check these",
    which(names(person_sheet) %in% c("What the saved pages say",
                                     "Page addresses", "Notes")), 55
  )
  openxlsx::addWorksheet(workbook, "Choices")
  openxlsx::writeData(workbook, "Choices", as.data.frame(check_answers))
  offer <- function(column, choice_range) {
    # the package warns about its own message format here, not about the sheet
    suppressWarnings(openxlsx::dataValidation(
      workbook, "Check these", which(names(person_sheet) == column),
      sheet_rows, type = "list", value = choice_range
    ))
  }
  offer("Same person?", "'Choices'!$A$2:$A$4")
  offer("Certificate the page names", "'Choices'!$B$2:$B$4")
  openxlsx::saveWorkbook(workbook, sheet_path, overwrite = FALSE)
}

#' Make the sheet that a person fills in
#'
#' Reads the ledger, picks the surgeons whose page names a urogynecology
#' certificate though the paper counts them as general, adds those on whom the
#' two reviewers differ, and writes one Excel file. The file leaves out what
#' the matching and the reviewers decided. A separate key says which case is
#' which. Nothing is looked up, and an existing sheet is never replaced.
#'
#' @param sheet_folder Folder that holds adjudication_ledger.csv. The sheet
#'   and its key are written there too.
#' @param n_certificate Number of certificate cases the tables report. The
#'   function stops if the ledger holds another number.
#' @param n_reviewers_differ Number of cases on which the reviewers differ,
#'   checked in the same way.
#' @param verbose TRUE writes counts and file paths to the console. Names are
#'   never written there.
#' @param use_excel TRUE writes an Excel file with instructions and lists to
#'   choose from. FALSE writes a plain csv file, for a computer without the
#'   openxlsx package.
#' @return Invisibly, a list with sheet_path and counts.
#' @examples
#' \dontrun{
#' # 1. The cases reported on December 30, 2026
#' written <- write_check_sheet(
#'   sheet_folder = "work_private/npi_validation/calibration",
#'   n_certificate = 9, n_reviewers_differ = 8, verbose = TRUE,
#'   use_excel = TRUE
#' )
#' written$counts$n_certificate
#' #> [1] 9
#'
#' # 2. The same, without messages
#' written <- write_check_sheet(
#'   sheet_folder = "work_private/npi_validation/calibration",
#'   n_certificate = 9, n_reviewers_differ = 8, verbose = FALSE,
#'   use_excel = FALSE
#' )
#' basename(written$sheet_path)
#' #> [1] "Check sheet for a person.csv"
#'
#' # 3. A count that doesn't fit the ledger stops before anything is written
#' write_check_sheet(
#'   sheet_folder = "work_private/npi_validation/calibration",
#'   n_certificate = 10, n_reviewers_differ = 8, verbose = TRUE,
#'   use_excel = TRUE
#' )
#' #> Error: Stop. The ledger holds 9 and 8 cases, expected 10 and 8
#' }
#' @importFrom assertthat assert_that
#' @importFrom dplyr distinct
#' @export
write_check_sheet <- function(
    sheet_folder, n_certificate = 9, n_reviewers_differ = 8, verbose = TRUE,
    use_excel = requireNamespace("openxlsx", quietly = TRUE)) {
  assertthat::assert_that(
    assertthat::is.string(sheet_folder), assertthat::is.number(n_certificate),
    assertthat::is.number(n_reviewers_differ), assertthat::is.flag(verbose),
    assertthat::is.flag(use_excel)
  )
  log_step("Folder: ", sheet_folder, verbose = verbose)
  both_paths <- file.path(sheet_folder, check_sheet_names)
  sheet_path <- both_paths[ifelse(use_excel, 1, 2)]
  assertthat::assert_that(
    !any(file.exists(both_paths)),
    msg = paste("Stop. Already there, and may be filled in:", sheet_folder)
  )
  ledger <- read_sheet(sheet_folder, "adjudication_ledger.csv")
  log_step("Read the ledger: ", nrow(ledger), " possible matches for ",
           dplyr::n_distinct(ledger$case), " surgeons", verbose = verbose)
  missing_columns <- setdiff(ledger_columns_needed, names(ledger))
  assertthat::assert_that(
    length(missing_columns) == 0,
    msg = paste("Stop. The ledger lacks:",
                paste(missing_columns, collapse = ", "))
  )
  counts <- count_check_cases(ledger)
  assertthat::assert_that(
    counts$n_certificate == n_certificate,
    counts$n_reviewers_differ == n_reviewers_differ,
    msg = paste0("Stop. The ledger holds ", counts$n_certificate, " and ",
                 counts$n_reviewers_differ, " cases, expected ", n_certificate,
                 " and ", n_reviewers_differ)
  )
  person_sheet <- make_person_sheet(ledger)
  if (use_excel) {
    save_person_workbook(person_sheet, sheet_path)
  } else {
    readr::write_excel_csv(person_sheet, sheet_path, na = "")
  }
  log_step("Certificate cases: ", counts$n_certificate,
           "; reviewers differ: ", counts$n_reviewers_differ, "; in both: ",
           counts$n_in_both, "; surgeons on the sheet: ", counts$n_cases,
           "; rows: ", nrow(person_sheet), verbose = verbose)
  log_step("Wrote ", sheet_path, ", which stays on this computer",
           verbose = verbose)
  order_check_cases(ledger) |>
    dplyr::distinct(.data$surgeon_number, .data$case, .data$is_certificate,
                    .data$is_disagreement) |>
    write_private("check_sheet_key.csv", sheet_folder, overwrite = FALSE,
                  verbose = verbose)
  invisible(list(sheet_path = sheet_path, counts = counts))
}
