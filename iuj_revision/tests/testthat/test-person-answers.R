# A person's marks settle the open cases, in a copy, and show what they would do
# to the paper's numbers. All names and numbers are made up.

purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)

# surgeons 1 to 4; surgeon 2 has two possible matches
make_original <- function() {
  tibble::tibble(
    Surgeon = c("1", "2", "2", "3", "4"),
    `Possible match` = c("A", "A", "B", "A", "A"),
    `AI: same person?` = c("Yes", "Yes", "No", "Can't tell", "Yes"),
    `AI: certificate` = c("Urogynecology", "Not shown", "Not shown",
                          "Urogynecology", "Urogynecology"),
    `AI: certificate year` = c("2015", NA, NA, NA, NA),
    `Answered by` = "AI reviewer", `Do you agree?` = NA_character_,
    `Your answer, if not` = NA_character_, `Your name` = NA_character_
  )
}
mark_all <- function(marks, own = NA_character_) {
  dplyr::mutate(make_original(), `Do you agree?` = marks,
                `Your answer, if not` = own, `Your name` = "Made Up")
}
make_key <- function() {
  tibble::tibble(surgeon_number = as.character(1:4), case = 11:14,
                 is_certificate = c("TRUE", "FALSE", "TRUE", "TRUE"),
                 is_disagreement = c("FALSE", "TRUE", "FALSE", "TRUE"))
}
make_small_ledger <- function() {
  tibble::tibble(
    case = c(11, 12, 12, 13, 14, 15), candidate = c("A", "A", "B", "A", "A", "A"),
    npi = c("n1", "n2", "n2", "n3", "n4", "n5"),
    board_id = c("b1", "b2", "b9", NA, "b4", "b5"),
    identity_outcome = c("confirmed", "ambiguous", "insufficient evidence",
                         "no listed person", "ambiguous", "confirmed"),
    is_calibration = c("TRUE", "TRUE", "TRUE", "FALSE", "FALSE", "TRUE"),
    rule_accepted_id = c(NA, "b2", "b2", NA, NA, "b5"),
    old_link_id = c("b1", "b9", "b9", NA, "b4", "b5")
  )
}
save_book <- function(rows, file_path, title_row = FALSE, tab = "Check these") {
  book <- openxlsx::createWorkbook()
  openxlsx::addWorksheet(book, "Export Summary")
  openxlsx::writeData(book, "Export Summary", "From Numbers")
  openxlsx::addWorksheet(book, tab)
  if (title_row) openxlsx::writeData(book, tab, "Table 1")
  openxlsx::writeData(book, tab, rows, startRow = 1 + title_row)
  openxlsx::saveWorkbook(book, file_path, overwrite = TRUE)
}

testthat::test_that("Hall of Shame: a sheet exported from Numbers is read", {
  folder <- withr::local_tempdir()
  save_book(make_original(), file.path(folder, ai_copy_name))
  testthat::expect_error(find_marked_sheet(folder), "No marked sheet")
  save_book(mark_all(c("agree ", "Agree", "AGREE", "Can\u2019t tell",
                       "Disagree")),
            file.path(folder, "Any name.xlsx"), title_row = TRUE,
            tab = "Check these - Table 1")
  marked_path <- find_marked_sheet(folder)
  testthat::expect_equal(basename(marked_path), "Any name.xlsx")
  marked <- read_marks(marked_path)
  testthat::expect_equal(marked$mark, c("Agree", "Agree", "Agree",
                                        "Can't tell", "Disagree"))
  save_book(mark_all("Agree"), file.path(folder, "Another.xlsx"))
  testthat::expect_error(find_marked_sheet(folder), "2 marked sheets")
})

testthat::test_that("a mark settles a row only when it says something", {
  settled <- settle_rows(tidy_marks(mark_all(
    c("Agree", "Agree", NA, "Agree", "Disagree"),
    c(NA, NA, NA, NA, "No, another person")
  )))
  testthat::expect_equal(settled$final_same,
                         c("Yes", "Yes", "Can't tell", "Can't tell", "No"))
  # agreeing with "can't tell" settles nothing
  testthat::expect_equal(settled$final_certificate[4], "Not settled")
  unclear <- settle_rows(tidy_marks(mark_all("Disagree", "see my note")))
  testthat::expect_true(all(unclear$final_same == "Can't tell"))
  testthat::expect_true(all(unclear$needs_reading))
  own <- settle_rows(tidy_marks(mark_all("Disagree",
                                         "Yes, but general only")))
  testthat::expect_true(all(own$final_same == "Yes"))
  testthat::expect_true(all(own$final_certificate == "General only"))
})

testthat::test_that("Hall of Shame: changed AI answers and double yes stop it", {
  marked <- tidy_marks(mark_all("Agree"))
  testthat::expect_silent(check_marks(marked, tidy_marks(make_original())))
  changed <- dplyr::mutate(marked, ai_same = "Yes")
  testthat::expect_error(check_marks(changed, tidy_marks(make_original())),
                         "AI's answers")
  testthat::expect_error(check_marks(marked[-1, ],
                                     tidy_marks(make_original())), "rows")
  # a decimal from Numbers is still the same surgeon
  decimal <- tidy_marks(dplyr::mutate(
    mark_all("Agree"), Surgeon = paste0(.data$Surgeon, ".0"),
    `AI: certificate year` = c("2015.0", NA, NA, NA, NA)
  ))
  testthat::expect_silent(check_marks(decimal, tidy_marks(make_original())))
  both <- settle_rows(tidy_marks(mark_all("Disagree", "Yes")))
  testthat::expect_error(stop_if_two_people(both), "two people")
})

testthat::test_that("the ledger's counts follow the person, in a copy", {
  settled <- settle_rows(tidy_marks(mark_all(
    c("Agree", "Agree", "Agree", "Agree", "Disagree"),
    c(NA, NA, NA, NA, "No")
  )))
  after <- apply_person(make_small_ledger(), settled, make_key())
  testthat::expect_equal(after$identity_outcome,
                         c("confirmed", "confirmed", "incorrect",
                           "no listed person", "incorrect", "confirmed"))
  counted <- count_after_person(make_small_ledger(), after)
  pick <- function(when, matching) dplyr::filter(
    counted, .data$when == !!when, .data$matching == !!matching
  )
  # the paper's link for surgeon 2 went to the person now ruled out
  testthat::expect_equal(pick("after", "Paper's matching")$n_wrong, 1)
  testthat::expect_equal(pick("before", "Paper's matching")$n_wrong, 0)
  testthat::expect_equal(pick("after", "New matching")$n_settled, 2)
})

testthat::test_that("moving surgeons changes the share the way sums say", {
  volume_rows <- tibble::tibble(
    Rndrng_NPI = rep(c("n1", "n4", "u1", "o1"), each = 2),
    puf_year = rep(c(2013, 2023), 4),
    specialty_group = rep(c("General OB/GYN", "General OB/GYN",
                            "URPS (OB/GYN)", "Urology"), each = 2),
    n_services = c(10, 20, 10, 10, 50, 60, 30, 10)
  )
  moved <- tibble::tibble(npi = c("n1", "n4"),
                          certificate_year = c(2015, NA))
  shares <- compare_what_if(volume_rows, moved)
  pick <- function(version) dplyr::filter(shares, .data$version == !!version)
  testthat::expect_equal(pick(what_if_names[[1]])$pct_first, 50)
  testthat::expect_equal(pick(what_if_names[[1]])$rise, 10)
  testthat::expect_equal(pick(what_if_names[[2]])$pct_first, 70)
  testthat::expect_equal(pick(what_if_names[[2]])$pct_last, 90)
  # with a year, only from that year; without one, left as in the paper
  testthat::expect_equal(pick(what_if_names[[3]])$pct_first, 50)
  testthat::expect_equal(pick(what_if_names[[3]])$pct_last, 80)
  # nobody confirmed changes nothing
  none <- compare_what_if(volume_rows, moved[0, ])
  testthat::expect_equal(length(unique(none$rise)), 1)
})

testthat::test_that("the whole step reads only, and prints no name", {
  folder <- withr::local_tempdir()
  readr::write_csv(make_small_ledger(),
                   file.path(folder, "adjudication_ledger.csv"), na = "")
  readr::write_csv(make_key(), file.path(folder, "check_sheet_key.csv"))
  save_book(make_original(), file.path(folder, ai_copy_name))
  marked_path <- file.path(folder, "Check sheet marked.xlsx")
  save_book(mark_all("Agree"), marked_path)
  before <- tools::md5sum(list.files(folder, full.names = TRUE))
  volume_rows <- tibble::tibble(
    Rndrng_NPI = rep(c("n1", "n4", "u1", "o1"), each = 2),
    puf_year = rep(c(2013, 2023), 4),
    specialty_group = rep(c("General OB/GYN", "General OB/GYN",
                            "URPS (OB/GYN)", "Urology"), each = 2),
    n_services = c(10, 20, 10, 10, 50, 60, 30, 10)
  )
  shown <- utils::capture.output(shown_too <- testthat::capture_messages(
    person_tables <- use_person_marks(folder, volume_rows, known_rise = 10,
                                      marked_path = NULL, verbose = TRUE)
  ))
  testthat::expect_equal(tools::md5sum(names(before)), before)
  testthat::expect_false(any(grepl("Made Up|\\bn[1-5]\\b",
                                   c(shown, shown_too, unlist(person_tables)))))
  testthat::expect_equal(person_tables$marks$n_rows[
    person_tables$marks$mark == "Agree"], 5)
  testthat::expect_equal(person_tables$moved$n_surgeons, 2)
  testthat::expect_error(use_person_marks(folder, volume_rows, 16.4, NULL,
                                          FALSE), "already reported")
})
