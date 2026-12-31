# Written before R/18f_supplement_figures.R: the waterfall and the heat map.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)
sources <- readr::read_csv(
  testthat::test_path("..", "..", "tables", "free_checks",
                      "rise_sources_by_group.csv"), show_col_types = FALSE
)
toy_grid <- tidyr::expand_grid(urogynecologist_loss_pct = seq(0, 70, 5),
                               generalist_loss_pct = seq(0, 70, 5)) |>
  dplyr::mutate(predicted_rise = NA_real_,
                pct_of_rise = 3 * generalist_loss_pct -
                  1.5 * urogynecologist_loss_pct)

testthat::test_that("the waterfall starts at 58.6, ends at 75.0 and adds up", {
  steps <- build_waterfall_steps(sources, 58.565, 74.952, FALSE)
  testthat::expect_equal(round(steps$bar_end[1], 1), 58.6)
  testthat::expect_equal(round(steps$bar_end[nrow(steps)], 1), 75)
  inner <- steps[2:5, ]
  testthat::expect_equal(round(inner$points, 1), c(12.2, 3.2, 2.2, -1.2))
  testthat::expect_equal(inner$bar_start[-1], inner$bar_end[-4])
  testthat::expect_equal(inner$bar_end[4], 74.952, tolerance = 1e-4)
})

testthat::test_that("hall of shame: a lost group leaves a gap and stops", {
  testthat::expect_error(
    build_waterfall_steps(dplyr::filter(sources, points > 0), 58.565, 74.952,
                          FALSE), "do not add up"
  )
})

testthat::test_that("the grid keeps every pair once and finds who reaches 100", {
  tiles <- build_grid_tiles(toy_grid, FALSE)
  testthat::expect_equal(nrow(tiles), 225)
  testthat::expect_setequal(as.character(unique(tiles$band)),
                            c("Under 0%", "0 to 49%", "50 to 99%",
                              "100% or more"))
  testthat::expect_true(all(tiles$pct_of_rise[tiles$band ==
                                                "100% or more"] >= 100))
  testthat::expect_error(build_grid_tiles(toy_grid[-1, ], FALSE), "every pair")
})

testthat::test_that("both figures draw", {
  steps <- build_waterfall_steps(sources, 58.565, 74.952, FALSE)
  purrr::walk(list(plot_waterfall(steps), plot_loss_grid(toy_grid, FALSE)),
              function(one_plot) {
                testthat::expect_s3_class(one_plot, "ggplot")
                testthat::expect_no_error(ggplot2::ggplotGrob(one_plot))
              })
})
