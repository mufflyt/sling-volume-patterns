# The last year a doctor appears in Medicare's files. Every doctor is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")

make_activity <- function(npi, billing_years, prescribing_years) {
  tibble::tibble(Rndrng_NPI = npi, year = 2013:2023) |>
    dplyr::mutate(is_billing = .data$year %in% billing_years,
                  is_prescribing = .data$year %in% prescribing_years)
}

testthat::test_that("the later of billing and prescribing counts", {
  last_years <- find_last_medicare_year(dplyr::bind_rows(
    make_activity("1", 2013:2016, 2013:2018),
    make_activity("2", 2013:2020, 2013),
    make_activity("3", 2014, integer(0))
  ))
  testthat::expect_equal(last_years$Rndrng_NPI, c("1", "2", "3"))
  testthat::expect_equal(last_years$last_year, c(2018L, 2020L, 2014L))
})

testthat::test_that("Hall of Shame: a gap is not the end", {
  # missing in 2016 and 2017, back in 2018
  last_years <- find_last_medicare_year(
    make_activity("1", c(2013:2015, 2018), integer(0))
  )
  testthat::expect_equal(last_years$last_year, 2018L)
})

testthat::test_that("a doctor who never appears has no last year", {
  last_years <- find_last_medicare_year(
    make_activity("1", integer(0), integer(0))
  )
  testthat::expect_equal(nrow(last_years), 1)
  testthat::expect_true(is.na(last_years$last_year))
})

silent_rows <- function(n_early, n_middle, n_late, n_deactivated = 0) {
  n_all <- n_early + n_middle + n_late
  tibble::tibble(
    specialty_group = rep(c("Urology", "OB/GYN"), length.out = n_all),
    last_year = rep(c(2014L, 2017L, 2020L), c(n_early, n_middle, n_late)),
    last_sling_year = 2014L,
    deactivated_on = as.Date(ifelse(seq_len(n_all) <= n_deactivated,
                                    "2020-06-30", NA))
  )
}

testthat::test_that("medians, periods and gaps are right", {
  summary_rows <- summarise_last_years(silent_rows(20, 20, 20, 15))
  shown <- function(measure) summary_rows$shown[summary_rows$measure == measure]
  testthat::expect_equal(shown("Last year in Medicare, all"),
                         "2017 (2014 to 2020)")
  testthat::expect_equal(shown("Last year 2013 to 2015"), "20 (33.3)")
  testthat::expect_equal(shown("Years from last sling, all"), "3 (0 to 6)")
  # 15 doctors last seen in 2014 and deactivated in 2020
  testthat::expect_equal(shown("Years from last year to deactivation"),
                         "6 (6 to 6)")
  testthat::expect_equal(sum(summary_rows$n[summary_rows$part == "Period"]
                             == "20"), 3)
})

testthat::test_that("small groups are hidden, and can't be worked out", {
  summary_rows <- summarise_last_years(silent_rows(3, 20, 30, 5))
  periods <- summary_rows[summary_rows$part == "Period", ]
  testthat::expect_equal(periods$n, c("<11", "hidden", "30"))
  testthat::expect_equal(periods$shown, c("hidden", "hidden", "30 (56.6)"))
  gap_row <- summary_rows[summary_rows$part == "Deactivation", ]
  testthat::expect_equal(gap_row$n, "<11")
  testthat::expect_equal(gap_row$shown, "hidden")
  few_doctors <- summarise_last_years(silent_rows(2, 3, 4))
  testthat::expect_true(all(few_doctors$shown == "hidden"))
})

testthat::test_that("a last year outside the periods is refused", {
  testthat::expect_error(
    summarise_last_years(dplyr::mutate(silent_rows(20, 20, 20),
                                       last_year = 2022L)), "2013 to 2021"
  )
  testthat::expect_error(
    summarise_last_years(dplyr::mutate(silent_rows(20, 20, 20),
                                       last_year = NA_integer_)), "2013 to 2021"
  )
})

# 300 made-up generalists, of whom 201 to 300 stopped (from the opt-out test)
input_code <- as.list(
  parse(testthat::test_path("test-medicare-optout-run.R"))
)
is_builder <- purrr::map_lgl(input_code, function(expression) {
  startsWith(deparse(expression)[1], "write_optout_inputs <-")
})
eval(input_code[[which(is_builder)]])

testthat::test_that("the check runs from files to a table", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  inputs <- write_optout_inputs()
  report_path <- tempfile(fileext = ".csv")
  readr::write_lines(c(
    "NPPES Deactivated Records,", "NPI,NPPES Deactivation Date",
    paste0(1000000201:1000000240, ",05/03/2019")
  ), report_path)
  run_step <- function(step, ...) {
    run_last_year_check(inputs, report_path, step, ..., smallest_report = 40,
                        verbose = FALSE)
  }
  testthat::expect_error(run_step("full"), "Found 300 generalists, 100")
  full_table <- run_step("full", expected_counts = c(300, 100))
  shown <- function(measure) full_table$shown[full_table$measure == measure]
  # they bill until 2015 in the made-up files
  testthat::expect_equal(shown("Last year in Medicare, all"),
                         "2015 (2015 to 2015)")
  testthat::expect_equal(shown("Last year 2013 to 2015"), "100 (100.0)")
  testthat::expect_equal(shown("Years from last year to deactivation"),
                         "4 (4 to 4)")
  saved_table <- readr::read_file(file.path(
    inputs$tables_folder, "generalists", "activity", "last_medicare_year.csv"
  ))
  testthat::expect_no_match(saved_table, "1[05]0{3}")
})
