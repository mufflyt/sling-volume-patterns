# Written before R/14_certification_years.R. All physician rows are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")
urps_name <- "Female Pelvic Medicine & Reconstructive Surgery"

write_roster <- function(roster_rows) {
  roster_path <- tempfile(fileext = ".csv")
  readr::write_csv(roster_rows, roster_path)
  roster_path
}

testthat::test_that("certification years follow the study's own script", {
  abog_path <- write_roster(tibble::tibble(
    npi = c("1", "2", "3", "4", "5", "6.0"),
    subspecialty = c(urps_name, "MIG",
                     "Female Pelvic Medicine and Reconstructive Surgery",
                     "Gynecologic Oncology", "MIG", urps_name),
    sub1startdate = c("2013-06-01", "2020-01-01", "1999-01-01", "2014-01-01",
                      NA, "2015-06-01")
  ))
  year_rows <- build_certification_years(abog_path, FALSE)
  testthat::expect_equal(year_rows$npi, c("1", "2", "6"))
  testthat::expect_equal(year_rows$subspecialty, c("URPS", "MIGS", "URPS"))
  testthat::expect_equal(year_rows$cert_year, c(2013L, 2020L, 2015L))
})

testthat::test_that("Hall of Shame: a roster with no dates gives no years", {
  shame_path <- testthat::test_path("fixtures",
                                    "roster_without_dates_hall_of_shame.csv")
  testthat::expect_null(build_certification_years(shame_path, FALSE))
  # a date column that holds no usable date is no better
  testthat::expect_null(build_certification_years(write_roster(tibble::tibble(
    npi = "1", subspecialty = urps_name, sub1startdate = "June 2013"
  )), FALSE))
})

# 2013: two of four surgeons certified; later all three subspecialists are
toy_cohort <- tidyr::expand_grid(
  tibble::tibble(
    Rndrng_NPI = c("1", "2", "3", "4"),
    specialty_group = c("URPS (OB/GYN)", "URPS (OB/GYN)", "URPS (urology)",
                        "General OB/GYN")
  ), puf_year = c(2013, 2023)
) |>
  dplyr::mutate(annual_sling_count = 25)
right_years <- tibble::tibble(npi = c("1", "2"), subspecialty = "URPS",
                              cert_year = c(2013L, 2018L))

testthat::test_that("a surgeon counts as certified only from that year on", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  gated_share <- calculate_gated_share(load_study_code(study_repo), toy_cohort,
                                       right_years)
  testthat::expect_equal(gated_share$fixed_membership_pct, c(75, 75))
  testthat::expect_equal(gated_share$certification_gated_pct, c(50, 75))
})

testthat::test_that("the source that reproduces the paper is chosen", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  roster_with <- function(start_dates) {
    write_roster(tibble::tibble(npi = c("1", "2"), subspecialty = urps_name,
                                sub1startdate = start_dates))
  }
  no_dates <- testthat::test_path("fixtures",
                                  "roster_without_dates_hall_of_shame.csv")
  wrong_dates <- roster_with(c("2013-06-01", "2013-06-01"))
  right_dates <- roster_with(c("2013-06-01", "2018-06-01"))
  published_gated <- tibble::tibble(year = c(2013, 2023),
                                    certification_gated_pct = c(50.2, 74.8))
  study_code <- load_study_code(study_repo)
  choice <- choose_certification_years(
    study_code, toy_cohort, c(no_dates, wrong_dates, right_dates),
    published_gated, 1, FALSE
  )
  testthat::expect_equal(choice$candidate_check$chosen, c(FALSE, FALSE, TRUE))
  testthat::expect_equal(choice$candidate_check$has_dates,
                         c(FALSE, TRUE, TRUE))
  testthat::expect_equal(choice$certification_years$cert_year,
                         c(2013L, 2018L))
  # dates that do not reproduce the paper are never used
  no_match <- choose_certification_years(
    study_code, toy_cohort, c(no_dates, wrong_dates), published_gated, 1, FALSE
  )
  testthat::expect_null(no_match$certification_years)
  testthat::expect_false(any(no_match$candidate_check$chosen))
  # and no dates anywhere is an answer, not an error
  only_undated <- choose_certification_years(
    study_code, toy_cohort, no_dates, published_gated, 1, FALSE
  )
  testthat::expect_null(only_undated$certification_years)
  testthat::expect_equal(nrow(only_undated$candidate_check), 1)
})

testthat::test_that("the published shares are read and checked", {
  gated_rows <- readr::read_csv(
    testthat::test_path("..", "..", "inputs", "published_gated_share.csv"),
    show_col_types = FALSE
  )
  testthat::expect_equal(gated_rows$year, c(2013, 2023))
  testthat::expect_equal(gated_rows$certification_gated_pct, c(46.3, 74.2))
})
