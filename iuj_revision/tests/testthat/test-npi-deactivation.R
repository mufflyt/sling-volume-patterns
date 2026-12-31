# Which generalists have a deactivated NPI? Every doctor here is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)

# Medicare's report: a title line first, then the headings, all as text
write_report <- function(npi, stopped_on, report_path = NULL) {
  if (is.null(report_path)) report_path <- tempfile(fileext = ".xlsx")
  sheet_rows <- tibble::tibble(
    a = c("NPPES Deactivated Records as of Dec 14 2026", "NPI", npi),
    b = c(NA, "NPPES Deactivation Date", stopped_on)
  )
  openxlsx::write.xlsx(sheet_rows, report_path, colNames = FALSE)
  report_path
}
toy_npis <- c("1000000001", "1000000002", "1000000003")
toy_dates <- c("05/03/2019", "12/31/2023", "01/01/2024")

testthat::test_that("the report is read below its title line", {
  report_rows <- read_deactivation_report(write_report(toy_npis, toy_dates),
                                          smallest_report = 3, verbose = FALSE)
  testthat::expect_equal(names(report_rows), c("npi", "deactivated_on"))
  testthat::expect_equal(report_rows$npi, toy_npis)
  testthat::expect_equal(
    report_rows$deactivated_on,
    as.Date(c("2019-05-03", "2023-12-31", "2024-01-01"))
  )
})

testthat::test_that("the date limit includes its own day", {
  found <- find_deactivated_npis(
    c("1000000004", "1000000003", "1000000002", "1000000001"),
    write_report(toy_npis, toy_dates), by_date = as.Date("2023-12-31"),
    smallest_report = 3, verbose = FALSE
  )
  testthat::expect_equal(found$npi, c("1000000004", "1000000003",
                                      "1000000002", "1000000001"))
  testthat::expect_equal(found$is_deactivated, c(FALSE, TRUE, TRUE, TRUE))
  testthat::expect_equal(found$deactivated_by_date,
                         c(FALSE, FALSE, TRUE, TRUE))
})

testthat::test_that("numeric NPIs work, and unusable ones stay unknown", {
  report_path <- write_report(toy_npis, toy_dates)
  testthat::expect_true(find_deactivated_npis(
    1000000001, report_path, smallest_report = 3, verbose = FALSE
  )$is_deactivated)
  testthat::expect_equal(
    find_deactivated_npis(c(NA, "", "12"), report_path, smallest_report = 3,
                          verbose = FALSE)$is_deactivated,
    rep(NA, 3)
  )
  testthat::expect_equal(
    nrow(find_deactivated_npis(character(), report_path, smallest_report = 3,
                               verbose = FALSE)), 0
  )
})

testthat::test_that("Hall of Shame: repeated NPIs don't add doctors", {
  # one doctor on two lines keeps the first date, and stays one row
  report_path <- write_report(rep("1000000001", 2),
                              c("06/01/2020", "05/03/2019"))
  found <- find_deactivated_npis("1000000001", report_path,
                                 smallest_report = 1, verbose = FALSE)
  testthat::expect_equal(nrow(found), 1)
  testthat::expect_equal(found$deactivated_on, as.Date("2019-05-03"))
  # a doctor who is asked for twice gets two rows, in the order asked
  twice <- find_deactivated_npis(rep("1000000001", 2), report_path,
                                 smallest_report = 1, verbose = FALSE)
  testthat::expect_equal(twice$is_deactivated, c(TRUE, TRUE))
})

testthat::test_that("Hall of Shame: Excel day numbers and blank dates", {
  report_path <- write_report(toy_npis, c("43588", NA, "2024-01-01"))
  report_rows <- read_deactivation_report(report_path, smallest_report = 3,
                                          verbose = FALSE)
  testthat::expect_equal(report_rows$deactivated_on,
                         as.Date(c("2019-05-03", NA, "2024-01-01")))
  # deactivated, but on an unknown day: never guessed as in time
  found <- find_deactivated_npis("1000000002", report_path,
                                 smallest_report = 3, verbose = FALSE)
  testthat::expect_true(found$is_deactivated)
  testthat::expect_true(is.na(found$deactivated_by_date))
  testthat::expect_error(
    read_deactivation_report(write_report(toy_npis, c("soon", "x", "y")),
                             smallest_report = 3, verbose = FALSE), "dates"
  )
})

testthat::test_that("a short report or a web page is refused", {
  testthat::expect_error(
    read_deactivation_report(write_report(toy_npis, toy_dates),
                             verbose = FALSE), "short"
  )
  page_path <- tempfile(fileext = ".xlsx")
  openxlsx::write.xlsx(tibble::tibble(a = "You need to enable JavaScript"),
                       page_path)
  testthat::expect_error(
    read_deactivation_report(page_path, smallest_report = 1,
                             verbose = FALSE), "headings"
  )
})

testthat::test_that("the report is downloaded, unzipped and kept", {
  source_folder <- tempfile("source")
  dir.create(source_folder)
  report_path <- file.path(source_folder, "report.xlsx")
  write_report(toy_npis, toy_dates, report_path)
  zip_path <- file.path(source_folder, "report.zip")
  utils::zip(zip_path, report_path, flags = "-qj")
  address <- paste0("file://", zip_path)
  download_folder <- tempfile("downloaded")
  saved <- download_deactivation_report(download_folder, address, "file://",
                                        verbose = FALSE)
  testthat::expect_equal(list.files(download_folder), "report.xlsx")
  testthat::expect_equal(basename(saved), "report.xlsx")
  file.remove(zip_path)
  testthat::expect_equal(
    download_deactivation_report(download_folder, address, "file://",
                                 verbose = FALSE), saved
  )
  testthat::expect_error(
    download_deactivation_report(tempfile(), address, verbose = FALSE),
    "not on"
  )
})

testthat::test_that("small groups are hidden, also as a difference", {
  group_of <- function(status, n_early, n_late, n_group) {
    tibble::tibble(
      practice_status = factor(status, levels = status_levels),
      is_deactivated = rep(c(TRUE, FALSE), c(n_early + n_late,
                                             n_group - n_early - n_late)),
      deactivated_by_date = rep(c(TRUE, FALSE), c(n_early, n_group - n_early))
    )
  }
  group_table <- summarise_deactivated(dplyr::bind_rows(
    group_of(status_levels[4], 20, 5, 57), group_of(status_levels[3], 3, 0, 31),
    group_of(status_levels[2], 0, 0, 232), group_of(status_levels[1], 0, 70, 78)
  ))
  testthat::expect_equal(group_table$practice_status, status_levels)
  # 25 and 20 would show that 5 came later, so the earlier count is hidden
  testthat::expect_equal(group_table$n_deactivated,
                         c("hidden", "0", "<11", "25"))
  testthat::expect_equal(group_table$n_deactivated_by_date,
                         c("0", "0", "<11", "hidden"))
  testthat::expect_equal(group_table$pct_deactivated,
                         c("hidden", "0.0", "hidden", "43.9"))
  testthat::expect_equal(group_table$n_group, c("78", "232", "31", "57"))
})

testthat::test_that("the log shows no NPI and no small total", {
  logged <- testthat::capture_messages(find_deactivated_npis(
    toy_npis, write_report(toy_npis, toy_dates), smallest_report = 3,
    verbose = TRUE
  )) |> paste(collapse = "\n")
  testthat::expect_no_match(logged, "10000000")
  testthat::expect_match(logged, "Deactivated: <11 of 3")
})
