# Checking any CSV or series of NPIs. Every doctor here is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)

# 1234567893 and 1000000004 pass the check digit; 1000000001 does not
toy_folder <- function() {
  list_folder <- tempfile("npi_lists")
  report_folder <- file.path(list_folder, "deactivated", "2026-12-14")
  optout_folder <- file.path(list_folder, "optout")
  dir.create(report_folder, recursive = TRUE)
  dir.create(optout_folder)
  readr::write_lines(
    c("NPPES Deactivated Records,", "NPI,NPPES Deactivation Date",
      "1234567893,05/03/2019"), file.path(report_folder, "report.csv")
  )
  readr::write_lines(
    c("NPI,Optout Effective Date,Optout End Date",
      "1000000004,03/10/2015,03/10/2027"),
    file.path(optout_folder, "optout_2026-10.csv")
  )
  list_folder
}
write_doctors <- function(csv_lines) {
  csv_path <- tempfile(fileext = ".csv")
  readr::write_lines(csv_lines, csv_path)
  csv_path
}

testthat::test_that("a series of NPIs gives one row each, in order", {
  checked <- check_npi_deactivated(
    c("1000000004", "1234567893", NA, "1234567893"), toy_folder(),
    smallest_report = 1, verbose = FALSE
  )
  testthat::expect_equal(names(checked), c("npi", "npi_is_valid",
                                           "is_deactivated", "deactivated_on"))
  testthat::expect_equal(checked$npi,
                         c("1000000004", "1234567893", NA, "1234567893"))
  testthat::expect_equal(checked$is_deactivated, c(FALSE, TRUE, NA, TRUE))
  testthat::expect_equal(checked$deactivated_on[2], as.Date("2019-05-03"))
})

testthat::test_that("numbers and factors work like text", {
  list_folder <- toy_folder()
  testthat::expect_true(check_npi_deactivated(
    1234567893, list_folder, smallest_report = 1, verbose = FALSE
  )$is_deactivated)
  testthat::expect_true(check_npi_opted_out(
    factor("1000000004"), list_folder, verbose = FALSE
  )$is_opted_out)
})

testthat::test_that("a CSV keeps its rows and columns", {
  csv_path <- write_doctors(c("Doctor,NPI,Zip", "A,1234567893,00123",
                              "B,1000000004,80204", "C,,80204"))
  list_folder <- toy_folder()
  checked <- check_npi_deactivated(csv_path, list_folder, smallest_report = 1,
                                   verbose = FALSE)
  testthat::expect_equal(names(checked)[1:3], c("Doctor", "NPI", "Zip"))
  testthat::expect_equal(checked$Zip, c("00123", "80204", "80204"))
  testthat::expect_equal(checked$is_deactivated, c(TRUE, FALSE, NA))
  opted <- check_npi_opted_out(csv_path, list_folder, verbose = FALSE)
  testthat::expect_equal(opted$is_opted_out, c(FALSE, TRUE, NA))
  testthat::expect_equal(opted$optout_status, c(
    "Not on any list", "Still opted out", "No usable NPI"
  ))
})

testthat::test_that("the NPI column is found, or asked for", {
  list_folder <- toy_folder()
  check_file <- function(csv_lines, ...) {
    check_npi_deactivated(write_doctors(csv_lines), list_folder, ...,
                          smallest_report = 1, verbose = FALSE)
  }
  testthat::expect_true(
    check_file(c("Rndrng_NPI,x", "1234567893,1"))$is_deactivated
  )
  # "npi" itself wins over a longer name
  testthat::expect_true(
    check_file(c("npi_old,npi", "1000000004,1234567893"))$is_deactivated
  )
  testthat::expect_error(check_file(c("npi_a,npi_b", "1,2")), "npi_column")
  testthat::expect_true(check_file(
    c("npi_a,npi_b", "1000000004,1234567893"), npi_column = "npi_b"
  )$is_deactivated)
  testthat::expect_error(check_file(c("name", "A")), "npi_column")
  testthat::expect_error(
    check_file(c("npi", "1234567893"), npi_column = "id"), "no column"
  )
})

testthat::test_that("Hall of Shame: a CSV without a heading loses no one", {
  checked <- check_npi_deactivated(
    write_doctors(c("1234567893", "1000000004")), toy_folder(),
    smallest_report = 1, verbose = FALSE
  )
  testthat::expect_equal(checked$npi, c("1234567893", "1000000004"))
  testthat::expect_equal(checked$is_deactivated, c(TRUE, FALSE))
})

testthat::test_that("Hall of Shame: Excel's 1.23457E+09 is not an NPI", {
  checked <- check_npi_deactivated(
    write_doctors(c("npi", "1.23457E+09")), toy_folder(),
    smallest_report = 1, verbose = FALSE
  )
  testthat::expect_true(is.na(checked$is_deactivated))
  testthat::expect_false(checked$npi_is_valid)
})

testthat::test_that("a mistyped NPI is marked by its check digit", {
  testthat::expect_equal(
    has_valid_check_digit(c("1234567893", "1234567839", "123", NA)),
    c(TRUE, FALSE, FALSE, FALSE)
  )
})

testthat::test_that("a missing file is not taken for an NPI", {
  testthat::expect_error(check_npi_deactivated("nowhere.csv", toy_folder()),
                         "No file")
  testthat::expect_error(check_npi_opted_out(character(), toy_folder()),
                         "at least one")
})

testthat::test_that("the checks chain, and save only when asked", {
  list_folder <- toy_folder()
  first_path <- tempfile(fileext = ".csv")
  check_npi_deactivated(c("1234567893", "1000000004"), list_folder,
                        save_to = first_path, smallest_report = 1,
                        verbose = FALSE)
  both <- check_npi_opted_out(first_path, list_folder, verbose = FALSE)
  testthat::expect_equal(both$is_deactivated, c("TRUE", "FALSE"))
  testthat::expect_equal(both$is_opted_out, c(FALSE, TRUE))
  testthat::expect_equal(sum(names(both) == "npi_is_valid"), 1)
  testthat::expect_error(
    check_npi_deactivated("1234567893", list_folder, save_to = first_path,
                          smallest_report = 1, verbose = FALSE), "already"
  )
})

testthat::test_that("the window decides who counts as opted out", {
  opted <- function(from, to) check_npi_opted_out(
    "1000000004", toy_folder(), window_start = as.Date(from),
    window_end = as.Date(to), verbose = FALSE
  )$is_opted_out
  testthat::expect_true(opted("2022-01-01", "2023-12-31"))
  testthat::expect_false(opted("2013-01-01", "2014-12-31"))
})

testthat::test_that("the newest report is found on the registry's page", {
  page_path <- tempfile(fileext = ".html")
  readr::write_lines(c(
    "<a href='./NPPES_Data_Dissemination_December_2026.zip'>Full</a>",
    "<a href='./NPPES_Deactivated_NPI_Report_121426.zip'>V1</a>",
    "<a href='./NPPES_Deactivated_NPI_Report_121426_V2.zip'>V2</a>",
    "<a href='./NPPES_Deactivated_NPI_Report_011127_V2.zip'>V2</a>"
  ), page_path)
  newest <- find_newest_report(paste0("file://", page_path))
  testthat::expect_equal(newest$report_date, as.Date("2027-01-11"))
  testthat::expect_equal(
    basename(newest$address), "NPPES_Deactivated_NPI_Report_011127_V2.zip"
  )
  readr::write_lines("nothing here", page_path)
  testthat::expect_error(find_newest_report(paste0("file://", page_path)),
                         "No report")
})

testthat::test_that("the catalog is read one dataset a month, old or new", {
  one_file <- function(url, title = NULL) {
    list(title = title, mediaType = "text/csv", downloadURL = url)
  }
  catalog_path <- tempfile(fileext = ".json")
  jsonlite::write_json(list(dataset = list(
    list(title = "Opt Out Affidavits : 2023-05-31",
         distribution = list(one_file("https://data.cms.gov/b.csv"),
                             list(format = "API", accessURL = "x"))),
    list(title = "Opt Out Affidavits", distribution = list(
      one_file("https://data.cms.gov/a.csv", "Opt Out Affidavits : 2023-04-30")
    )),
    list(title = "Something else : 2023-06-30",
         distribution = list(one_file("https://data.cms.gov/c.csv")))
  )), catalog_path, auto_unbox = TRUE)
  catalog_lists <- read_optout_catalog(catalog_path)
  testthat::expect_equal(catalog_lists$list_month, c("2023-04", "2023-05"))
  testthat::expect_equal(basename(catalog_lists$url), c("a.csv", "b.csv"))
  # an unreadable catalog falls back on the saved addresses
  saved_file <- write_doctors(c("list_month,url", "2023-04,https://a"))
  testthat::expect_equal(
    read_optout_catalog_or_saved(tempfile(), saved_file, verbose = FALSE)$url,
    "https://a"
  )
})
