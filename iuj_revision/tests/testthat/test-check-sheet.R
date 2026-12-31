# The sheet a person fills in: the right surgeons, no hint of what the matching
# or the AI reviewers decided, and never written over. All names are made up.

purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)

make_ledger_rows <- function() {
  differ <- discrepancy_kinds[["reviewers"]]
  urogyn <- discrepancy_kinds[["urogyn_shown"]]
  tibble::tibble(
    case = c(1, 2, 2, 3, 4, 5), candidate = c("A", "A", "B", "A", "A", "A"),
    npi = "1234567893", board_id = "77", surgeon_names = "Made Up",
    surgeon_places = "Town CO", surgeon_degree = "MD",
    surgeon_graduated = "1999", listed_name = "Made Q Up",
    listed_city = "Town", listed_state = "CO", listed_degree = "MD",
    listed_obgyn_board_year = "2005",
    source_addresses = c("https://a.example/1", NA, NA, "https://a.example/3",
                         "https://a.example/4", "https://a.example/5"),
    read_on = "2026-12-29", what_the_pages_say = "Identity: a name",
    first_explanation = "HINT", second_explanation = "HINT",
    identity_outcome = "ambiguous", rule_decision = "HINT",
    discrepancies = c(urogyn, differ, differ,
                      paste(urogyn, differ, sep = " | "), "Something else", NA)
  )
}
save_ledger <- function(ledger_rows = make_ledger_rows()) {
  sheet_folder <- withr::local_tempdir(.local_envir = parent.frame())
  readr::write_csv(ledger_rows,
                   file.path(sheet_folder, "adjudication_ledger.csv"), na = "")
  sheet_folder
}

testthat::test_that("only the two kinds of case are on the sheet, once each", {
  picked <- pick_check_cases(make_ledger_rows())
  testthat::expect_setequal(picked$case, 1:3)
  testthat::expect_equal(nrow(picked), 4)
  counted <- count_check_cases(make_ledger_rows())
  testthat::expect_equal(counted$n_certificate, 2)
  testthat::expect_equal(counted$n_reviewers_differ, 2)
  testthat::expect_equal(counted$n_in_both, 1)
  testthat::expect_equal(counted$n_cases, 3)
})

testthat::test_that("Hall of Shame: nothing gives the AI's answer away", {
  sheet <- make_person_sheet(make_ledger_rows())
  testthat::expect_false(any(c(
    "npi", "board_id", "identity_outcome", "discrepancies", "rule_decision",
    "first_explanation", "case"
  ) %in% names(sheet)))
  testthat::expect_false(any(grepl("HINT|ambiguous|1234567893|differ",
                                   unlist(sheet))))
  testthat::expect_true(all(is.na(sheet[c("Same person?",
                                          "Certificate the page names")])))
  # every person who could match a surgeon stays beside that surgeon
  testthat::expect_equal(max(rle(sheet$Surgeon)$lengths), 2)
  testthat::expect_equal(sheet, make_person_sheet(make_ledger_rows()))
})

testthat::test_that("the file is written once and its counts are checked", {
  sheet_folder <- save_ledger()
  written <- write_check_sheet(sheet_folder, n_certificate = 2,
                               n_reviewers_differ = 2, verbose = FALSE)
  testthat::expect_true(file.exists(written$sheet_path))
  testthat::expect_equal(written$counts$n_cases, 3)
  saved <- openxlsx::read.xlsx(written$sheet_path, sheet = "Check these",
                               sep.names = " ")
  testthat::expect_equal(nrow(saved), 4)
  key <- read_sheet(sheet_folder, "check_sheet_key.csv")
  testthat::expect_setequal(key$case, 1:3)
  # a sheet that may be filled in is never replaced
  testthat::expect_error(write_check_sheet(sheet_folder, 2, 2, FALSE),
                         "Already there")
  testthat::expect_error(write_check_sheet(save_ledger(), 9, 8, FALSE),
                         "expected 9 and 8")
  thin <- save_ledger(dplyr::select(make_ledger_rows(), -"surgeon_places"))
  testthat::expect_error(write_check_sheet(thin, 2, 2, FALSE),
                         "lacks: surgeon_places")
})

testthat::test_that("a computer without openxlsx still gets a sheet", {
  sheet_folder <- save_ledger()
  written <- write_check_sheet(sheet_folder, 2, 2, FALSE, use_excel = FALSE)
  testthat::expect_match(written$sheet_path, "csv$")
  testthat::expect_equal(nrow(readr::read_csv(written$sheet_path,
                                              show_col_types = FALSE)), 4)
  testthat::expect_error(write_check_sheet(sheet_folder, 2, 2, FALSE),
                         "Already there")
})

testthat::test_that("Hall of Shame: the log holds no name", {
  sheet_folder <- save_ledger()
  shown <- testthat::capture_messages(
    write_check_sheet(sheet_folder, 2, 2, verbose = TRUE)
  )
  shown <- c(shown, utils::capture.output(count_check_cases(make_ledger_rows())))
  testthat::expect_false(any(grepl("Made|1234567893|Town", shown)))
})
