# An AI's answers go into a copy that says so, and a person marks each one.
# The person's own sheet stays empty. All names are made up.

purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)

page_a <- "https://a.example/1"
make_calibration_folder <- function() {
  sheet_folder <- withr::local_tempdir(.local_envir = parent.frame())
  tibble::tibble(
    case = c(1, 2, 2, 3), candidate = c("A", "A", "B", "A"),
    npi = "1234567893", surgeon_names = "Made Up", surgeon_places = "Town CO",
    surgeon_degree = "MD", surgeon_graduated = "1999",
    listed_name = "Made Q Up", listed_city = "Town", listed_state = "CO",
    listed_degree = "MD", listed_obgyn_board_year = "2005",
    source_addresses = page_a, read_on = "2026-12-29",
    what_the_pages_say = "Identity: a name",
    discrepancies = c(discrepancy_kinds[["urogyn_shown"]],
                      rep(discrepancy_kinds[["reviewers"]], 2),
                      paste(discrepancy_kinds[["urogyn_shown"]],
                            discrepancy_kinds[["reviewers"]], sep = " | "))
  ) |>
    readr::write_csv(file.path(sheet_folder, "adjudication_ledger.csv"),
                     na = "")
  write_check_sheet(sheet_folder, 2, 2, verbose = FALSE)
  sheet_folder
}
answer_rows <- function(ai_folder) {
  readr::read_csv(file.path(ai_folder, "rows_to_judge.csv"),
                  col_types = readr::cols(.default = "c")) |>
    dplyr::transmute(
      .data$row_id, same_person = "Yes", certificate = "Urogynecology",
      certificate_year = "2014", page_used = page_a, reason = "place and year"
    ) |>
    dplyr::mutate(same_person = ifelse(duplicated(stringr::str_extract(
      .data$row_id, "^[0-9]+"
    )), "No", .data$same_person))
}
save_answers <- function(answers, ai_folder) {
  readr::write_csv(answers, file.path(ai_folder, "ai_answers.csv"), na = "")
}

testthat::test_that("the reviewer gets the rows and nothing about the key", {
  sheet_folder <- make_calibration_folder()
  ai_folder <- file.path(withr::local_tempdir(), "ai")
  start_ai_check(sheet_folder, ai_folder, verbose = FALSE)
  testthat::expect_setequal(list.files(ai_folder), "rows_to_judge.csv")
  rows <- readr::read_file(file.path(ai_folder, "rows_to_judge.csv"))
  testthat::expect_false(grepl("1234567893|certificate case|differ|general in",
                               rows))
  testthat::expect_error(start_ai_check(sheet_folder, ai_folder, FALSE),
                         "Already there")
})

testthat::test_that("answers go to a marked copy; the person's sheet stays", {
  sheet_folder <- make_calibration_folder()
  ai_folder <- file.path(withr::local_tempdir(), "ai")
  start_ai_check(sheet_folder, ai_folder, verbose = FALSE)
  save_answers(answer_rows(ai_folder), ai_folder)
  person_path <- file.path(sheet_folder, check_sheet_names[["excel"]])
  before <- unname(tools::md5sum(person_path))
  counts <- finish_ai_check(sheet_folder, ai_folder, verbose = FALSE)
  testthat::expect_equal(unname(tools::md5sum(person_path)), before)
  copy <- openxlsx::read.xlsx(file.path(sheet_folder, ai_copy_name),
                              sheet = "Check these", sep.names = " ",
                              skipEmptyCols = FALSE)
  testthat::expect_equal(nrow(copy), 4)
  testthat::expect_true(all(copy[["Answered by"]] == "AI reviewer"))
  testthat::expect_true(all(is.na(copy[["Do you agree?"]])))
  testthat::expect_true("AI: same person?" %in% names(copy))
  # counts by surgeon, one line a kind, no names
  testthat::expect_equal(sum(counts$n_surgeons[counts$kind ==
                                                 "certificate case"]), 2)
  testthat::expect_equal(sum(counts$n_surgeons[counts$kind ==
                                                 "reviewers differ"]), 2)
  testthat::expect_false(any(grepl("Made|Town|example", unlist(counts))))
  testthat::expect_error(finish_ai_check(sheet_folder, ai_folder, FALSE),
                         "Already there")
})

testthat::test_that("Hall of Shame: careless answers stop the run", {
  sheet_folder <- make_calibration_folder()
  ai_folder <- file.path(withr::local_tempdir(), "ai")
  start_ai_check(sheet_folder, ai_folder, verbose = FALSE)
  good <- answer_rows(ai_folder)
  expect_stop <- function(answers, words) {
    save_answers(answers, ai_folder)
    testthat::expect_error(finish_ai_check(sheet_folder, ai_folder, FALSE),
                           words)
  }
  expect_stop(good[-1, ], "every row once")
  expect_stop(rbind(good, good[1, ]), "every row once")
  expect_stop(dplyr::mutate(good, same_person = "Maybe"), "same_person")
  expect_stop(dplyr::mutate(good, same_person = "Yes"), "two people")
  expect_stop(dplyr::mutate(good, reason = NA), "reason")
  expect_stop(dplyr::mutate(good, certificate_year = "around 2014"), "year")
  expect_stop(dplyr::mutate(good, page_used = "https://else.example"),
              "page")
  testthat::expect_false(file.exists(file.path(sheet_folder, ai_copy_name)))
})
