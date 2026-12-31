# An AI reviewer answers the check sheet in a copy that says so. The person's
# own sheet is only read. A person then marks each answer, because the protocol
# lets only a person settle these cases.

ai_copy_name <- "Check sheet with AI answers.xlsx"
ai_columns <- c("row_id", "same_person", "certificate", "certificate_year",
                "page_used", "reason")

#' @noRd
read_person_sheet <- function(sheet_folder) {
  sheet_path <- file.path(sheet_folder, check_sheet_names[["excel"]])
  assertthat::assert_that(file.exists(sheet_path),
                          msg = paste("Missing:", sheet_path))
  openxlsx::read.xlsx(sheet_path, sheet = "Check these", sep.names = " ",
                      skipEmptyCols = FALSE) |>
    tibble::as_tibble() |>
    dplyr::mutate(dplyr::across(dplyr::everything(), as.character),
                  row_id = paste0(.data$Surgeon, .data$`Possible match`))
}

#' @noRd
stop_if_there <- function(any_path) {
  assertthat::assert_that(!file.exists(any_path),
                          msg = paste("Stop. Already there:", any_path))
}

#' @noRd
start_ai_check <- function(sheet_folder, ai_folder, verbose = TRUE) {
  stop_if_there(ai_folder)
  person_rows <- read_person_sheet(sheet_folder)
  answer_start <- which(names(person_rows) == "Same person?")
  person_rows |>
    dplyr::select("row_id", dplyr::all_of(seq_len(answer_start - 1))) |>
    write_private("rows_to_judge.csv", ai_folder, verbose = verbose)
  log_step("Rows for the AI reviewer: ", nrow(person_rows), verbose = verbose)
}

#' @noRd
check_ai_answers <- function(ai_answers, person_rows) {
  stop_unless <- function(is_fine, problem) {
    assertthat::assert_that(isTRUE(is_fine), msg = paste("Stop.", problem))
  }
  stop_unless(all(ai_columns %in% names(ai_answers)),
              paste("ai_answers.csv needs:", paste(ai_columns, collapse = ", ")))
  stop_unless(
    !anyDuplicated(ai_answers$row_id) &&
      setequal(ai_answers$row_id, person_rows$row_id),
    "ai_answers.csv must answer every row once"
  )
  stop_unless(all(ai_answers$same_person %in% check_answers$same_person),
              "same_person has an answer that isn't on the list")
  stop_unless(all(ai_answers$certificate %in% check_answers$certificate),
              "certificate has an answer that isn't on the list")
  stop_unless(all(stringr::str_detect(ai_answers$reason, "\\S") %in% TRUE),
              "An answer has no reason")
  stop_unless(
    all(is.na(ai_answers$certificate_year) |
          stringr::str_detect(ai_answers$certificate_year, "^(19|20)\\d{2}$")),
    "A certificate year isn't a year"
  )
  joined <- dplyr::left_join(person_rows, ai_answers, by = "row_id",
                             relationship = "one-to-one")
  yes_counts <- dplyr::summarise(joined, n_yes = sum(.data$same_person == "Yes"),
                                 .by = "Surgeon")
  stop_unless(all(yes_counts$n_yes <= 1), "One surgeon is matched to two people")
  needs_page <- joined$same_person != "Can't tell" |
    joined$certificate != "Not shown"
  listed_page <- purrr::map2_lgl(
    joined$page_used, joined$`Page addresses`, function(used, listed) {
      !is.na(used) && used %in% stringr::str_split_1(
        dplyr::coalesce(listed, ""), stringr::fixed(" | ")
      )
    }
  )
  stop_unless(all(listed_page[needs_page]),
              "An answer doesn't name a page from its own row")
  joined
}

#' @noRd
make_ai_copy <- function(joined) {
  answer_start <- which(names(joined) == "Same person?")
  joined |>
    dplyr::select(dplyr::all_of(seq_len(answer_start - 1)),
                  dplyr::all_of(ai_columns[-1])) |>
    dplyr::rename(
      `AI: same person?` = "same_person", `AI: certificate` = "certificate",
      `AI: certificate year` = "certificate_year",
      `AI: page used` = "page_used", `AI: why` = "reason"
    ) |>
    dplyr::mutate(
      `Answered by` = "AI reviewer", `Do you agree?` = NA_character_,
      `Your answer, if not` = NA_character_, `Your name` = NA_character_
    )
}

#' @noRd
save_ai_workbook <- function(ai_copy, copy_path) {
  column_at <- function(columns) which(names(ai_copy) %in% columns)
  sheet_rows <- seq_len(nrow(ai_copy)) + 1
  every_column <- seq_along(ai_copy)
  yours <- column_at(c("Do you agree?", "Your answer, if not", "Your name"))
  workbook <- openxlsx::createWorkbook()
  openxlsx::addWorksheet(workbook, "Read first")
  openxlsx::writeData(workbook, "Read first", tibble::tibble(`Read first` = c(
    "An AI reviewer gave the answers in the columns that start with \"AI:\". No person has checked them yet.",
    "Read each row, open the page if you need to, and fill in the yellow columns: do you agree, your own answer if not, and your name.",
    "An answer counts as a person's only once you have marked it.",
    "The sheet holds names. Please keep it on this computer."
  )))
  openxlsx::setColWidths(workbook, "Read first", 1, 110)
  openxlsx::addWorksheet(workbook, "Check these")
  openxlsx::writeData(workbook, "Check these", ai_copy)
  openxlsx::freezePane(workbook, "Check these", firstActiveRow = 2,
                       firstActiveCol = 4)
  openxlsx::addStyle(
    workbook, "Check these",
    openxlsx::createStyle(wrapText = TRUE, valign = "top"), c(1, sheet_rows),
    every_column, gridExpand = TRUE
  )
  openxlsx::addStyle(
    workbook, "Check these", openxlsx::createStyle(fgFill = "#FFF6CC"),
    c(1, sheet_rows), yours, gridExpand = TRUE, stack = TRUE
  )
  openxlsx::setColWidths(workbook, "Check these", every_column, 18)
  openxlsx::setColWidths(
    workbook, "Check these",
    column_at(c("What the saved pages say", "Page addresses", "AI: why")), 55
  )
  openxlsx::addWorksheet(workbook, "Choices")
  openxlsx::writeData(workbook, "Choices",
                      data.frame(agree = c("Agree", "Disagree", "Can't tell")))
  suppressWarnings(openxlsx::dataValidation(
    workbook, "Check these", column_at("Do you agree?"), sheet_rows,
    type = "list", value = "'Choices'!$A$2:$A$4"
  ))
  openxlsx::saveWorkbook(workbook, copy_path, overwrite = FALSE)
}

#' @noRd
count_ai_answers <- function(joined, sheet_key) {
  answers <- joined |>
    dplyr::summarise(
      same_person = dplyr::case_when(
        any(.data$same_person == "Yes") ~ "Yes",
        all(.data$same_person == "No") ~ "No", TRUE ~ "Can't tell"
      ),
      certificate = paste(unique(.data$certificate), collapse = " or "),
      has_year = ifelse(any(!is.na(.data$certificate_year)), "yes", "no"),
      .by = "Surgeon"
    )
  kinds <- c("certificate case" = "is_certificate",
             "reviewers differ" = "is_disagreement")
  purrr::imap(kinds, function(key_column, kind) {
    in_kind <- sheet_key$surgeon_number[sheet_key[[key_column]] == "TRUE"]
    dplyr::filter(answers, .data$Surgeon %in% in_kind) |>
      dplyr::count(.data$same_person, .data$certificate, .data$has_year,
                   name = "n_surgeons") |>
      dplyr::mutate(kind = kind, .before = 1)
  }) |>
    dplyr::bind_rows()
}

#' Put an AI reviewer's answers in a marked copy of the check sheet
#'
#' Checks the reviewer's answers, writes them to a copy that says an AI gave
#' them, and leaves yellow columns for a person to agree or not. The person's
#' own sheet is only read.
#'
#' @param sheet_folder Folder with the check sheet and check_sheet_key.csv.
#' @param ai_folder Folder with the reviewer's ai_answers.csv.
#' @param verbose TRUE writes counts and paths to the console, never a name.
#' @return Counts of surgeons by kind of case and answer, without names.
#' @examples
#' \dontrun{
#' # 1. After the reviewer has answered every row
#' finish_ai_check(sheet_folder = "calibration", ai_folder = "ai_check",
#'                 verbose = TRUE)
#' #> kind              same_person  certificate    has_year  n_surgeons
#' #> certificate case  Yes          Urogynecology  no                 6
#'
#' # 2. The same, without messages
#' counts <- finish_ai_check(sheet_folder = "calibration",
#'                           ai_folder = "ai_check", verbose = FALSE)
#' sum(counts$n_surgeons[counts$kind == "certificate case"])
#' #> [1] 9
#'
#' # 3. A second run never replaces a copy that may be filled in
#' finish_ai_check(sheet_folder = "calibration", ai_folder = "ai_check",
#'                 verbose = TRUE)
#' #> Error: Stop. Already there: calibration/Check sheet with AI answers.xlsx
#' }
#' @importFrom dplyr left_join
#' @importFrom openxlsx read.xlsx
#' @export
finish_ai_check <- function(sheet_folder, ai_folder, verbose = TRUE) {
  assertthat::assert_that(
    assertthat::is.string(sheet_folder), assertthat::is.string(ai_folder),
    assertthat::is.flag(verbose)
  )
  copy_path <- file.path(sheet_folder, ai_copy_name)
  stop_if_there(copy_path)
  person_rows <- read_person_sheet(sheet_folder)
  ai_answers <- readr::read_csv(
    file.path(ai_folder, "ai_answers.csv"),
    col_types = readr::cols(.default = readr::col_character())
  )
  log_step("Answers read: ", nrow(ai_answers), " for ", nrow(person_rows),
           " rows", verbose = verbose)
  joined <- check_ai_answers(ai_answers, person_rows)
  save_ai_workbook(make_ai_copy(joined), copy_path)
  log_step("Wrote ", copy_path, ", which stays on this computer",
           verbose = verbose)
  sheet_key <- readr::read_csv(
    file.path(sheet_folder, "check_sheet_key.csv"),
    col_types = readr::cols(.default = readr::col_character())
  )
  count_ai_answers(joined, sheet_key)
}
