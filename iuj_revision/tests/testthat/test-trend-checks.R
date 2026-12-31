# Written before R/21_trend_checks.R.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)

straight_shares <- tibble::tibble(
  year = 2013:2023, n_urogynecologist = 100 * (50 + 2 * (0:10)),
  n_services = 10000
)
bent_shares <- dplyr::mutate(
  straight_shares, n_urogynecologist = 100 * (50 + 2 * pmin(0:10, 5))
)

testthat::test_that("a straight line keeps its slope in every check", {
  noisy <- dplyr::mutate(straight_shares, n_urogynecologist =
                           .data$n_urogynecologist + rep(c(5, -5), 6)[1:11])
  checked <- check_share_trend(noisy, verbose = FALSE)
  testthat::expect_equal(checked$slope, rep(2, nrow(checked)), tolerance = .02)
  testthat::expect_gt(checked$p_curved[1], .05)
})

testthat::test_that("a rise that stops is found to be curved", {
  noisy <- dplyr::mutate(bent_shares, n_urogynecologist =
                           .data$n_urogynecologist + rep(c(9, -9), 6)[1:11])
  checked <- check_share_trend(noisy, verbose = FALSE)
  testthat::expect_lt(checked$p_curved[1], .001)
  testthat::expect_lt(abs(checked$slope[checked$check == "2020 to 2023"]), .1)
})

testthat::test_that("years that move together get a wider interval", {
  slow_wave <- dplyr::mutate(
    straight_shares, n_urogynecologist = .data$n_urogynecologist +
      100 * c(1, 2, 3, 2, 1, -1, -2, -3, -2, -1, 1)
  )
  checked <- check_share_trend(slow_wave, verbose = FALSE)
  width <- checked$high - checked$low
  testthat::expect_gt(width[checked$check == "Years may be correlated"],
                      width[checked$check == "Main analysis"])
})

testthat::test_that("the paper's slope comes back from the saved counts", {
  saved <- readr::read_csv(testthat::test_path(
    "..", "..", "inputs", "annual_specialty_volume_dec27.csv"
  ), show_col_types = FALSE) |>
    count_urogynecologist_services()
  checked <- check_share_trend(saved, verbose = FALSE)
  first_check <- unlist(checked[1, c("slope", "low", "high")])
  testthat::expect_equal(unname(round(first_check, 2)), c(1.47, 1.08, 1.86))
})

testthat::test_that("Hall of Shame: a repeated or missing year stops", {
  testthat::expect_error(check_share_trend(
    dplyr::bind_rows(straight_shares, straight_shares[1, ]), verbose = FALSE
  ))
  testthat::expect_error(check_share_trend(straight_shares[-4, ],
                                           verbose = FALSE), "missing year")
})
