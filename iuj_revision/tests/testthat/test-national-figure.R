# Written before R/18e_national_files_figure.R. Figure 4 shows the slings in
# Medicare's national files by specialty from 2010, before certification.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)
saved_shares <- readr::read_csv(
  testthat::test_path("..", "..", "tables", "earlier_years",
                      "urology_shares.csv"), show_col_types = FALSE
)

testthat::test_that("each year has one count per specialty", {
  national_series <- build_national_series(saved_shares, 5, FALSE)
  testthat::expect_equal(nrow(national_series), 28)
  testthat::expect_equal(anyDuplicated(national_series[c("year", "specialty")]),
                         0)
  urologists <- dplyr::filter(national_series, specialty == "Urologists")
  testthat::expect_equal(urologists$n_slings[urologists$year == 2010], 27079)
  testthat::expect_equal(urologists$n_slings[urologists$year == 2023], 6686)
})

testthat::test_that("hall of shame: a doubled or missing year stops the run", {
  testthat::expect_error(
    build_national_series(dplyr::bind_rows(saved_shares, saved_shares[2, ]),
                          5, FALSE), "one row for every year"
  )
  testthat::expect_error(
    build_national_series(dplyr::filter(saved_shares, year != 2012), 5, FALSE),
    "one row for every year"
  )
  hidden_na <- saved_shares
  hidden_na$urology_services[2] <- NA
  testthat::expect_error(build_national_series(hidden_na, 5, FALSE), "missing")
  testthat::expect_error(build_national_series(saved_shares, 7, FALSE),
                         "one row for every year")
})

testthat::test_that("the paper's decreases come from the saved counts", {
  change <- purrr::map_dfr(c(1, 5, 10), ~ calculate_national_changes(
    saved_shares, .x, FALSE))
  pick <- function(group, first, last) {
    dplyr::filter(change, specialty == group, first_year == first,
                  last_year == last) |>
      dplyr::pull(pct_decrease) |>
      round(1)
  }
  testthat::expect_equal(pick("Urologists", 2010, 2012), c(34.9, 34.6, 34.3))
  testthat::expect_equal(pick("Obstetrician-gynecologists", 2010, 2012),
                         c(22.0, 24.6, 26.6))
  testthat::expect_equal(pick("Urologists", 2011, 2012), c(26.8, 23.0, 19.7))
  testthat::expect_equal(pick("Urologists", 2015, 2023), c(47.7, 39.3, 32.8))
  testthat::expect_equal(pick("Obstetrician-gynecologists", 2015, 2023),
                         c(-0.7, 1.0, 2.3))
})

testthat::test_that("2011 to 2012 is the urologists' steepest year before 2020", {
  yearly <- purrr::map_dfr(c(1, 5, 10), ~ calculate_national_changes(
    saved_shares, .x, FALSE)) |>
    dplyr::filter(specialty == "Urologists", last_year == first_year + 1,
                  last_year < 2020) |>
    dplyr::slice_max(pct_decrease, by = "hidden_as")
  testthat::expect_equal(yearly$last_year, c(2012, 2012, 2012))
})

testthat::test_that("the figure starts in 2010 and marks both events", {
  national_figure <- plot_national_slings(saved_shares, FALSE)
  testthat::expect_s3_class(national_figure, "ggplot")
  drawn <- purrr::map(seq_along(national_figure$layers),
                      ~ ggplot2::layer_data(national_figure, .x))
  labels <- unlist(purrr::map(drawn, "label"))
  testthat::expect_true(any(grepl("FDA", labels)))
  testthat::expect_true(any(grepl("certification", labels)))
  testthat::expect_equal(range(unlist(purrr::map(drawn, "xintercept"))),
                         c(2011, 2013))
})
