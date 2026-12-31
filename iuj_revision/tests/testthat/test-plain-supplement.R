# Written before R/18c_plain_figures.R. A reader who sees only a figure must
# be able to tell what every number counts.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)
input_path <- function(file_name) {
  testthat::test_path("..", "..", "inputs", file_name)
}
read_input <- function(file_name) {
  readr::read_csv(input_path(file_name), show_col_types = FALSE)
}
cohort_table <- read_input("cohort_table_dec27.csv")
biller_totals <- read_input("biller_totals_dec27.csv")
yearly_volume <- read_annual_specialty_volume(
  input_path("annual_specialty_volume_dec27.csv"), FALSE
)

yearly_concentration <- read_annual_concentration(
  file.path(testthat::test_path("..", "..", "inputs"),
            "annual_concentration_dec27.csv"), FALSE
)
group_gini <- read_input("annual_gini_by_group_dec27.csv")
national_by_year <- readr::read_csv(
  testthat::test_path("..", "..", "tables",
                      "table_s1_ascertainment_by_year.csv"),
  show_col_types = FALSE
)

testthat::test_that("Hall of Shame: supplement charts have no dashed line", {
  # "All surgeons (dashed)" and a dashed step to 2024 puzzled readers
  spread_plot <- plot_plain_spread(yearly_concentration, group_gini, FALSE)
  coverage_plot <- plot_plain_coverage(national_by_year, FALSE)
  all_layers <- c(
    purrr::map(seq_along(spread_plot[[1]]$layers),
               function(layer) ggplot2::layer_data(spread_plot[[1]], layer)),
    purrr::map(seq_along(coverage_plot$layers),
               function(layer) ggplot2::layer_data(coverage_plot, layer))
  )
  line_types <- purrr::map(all_layers, "linetype") |> unlist()
  testthat::expect_true(all(line_types %in% c(1, "solid")))
})

testthat::test_that("supplement axes explain themselves", {
  spread_plot <- plot_plain_spread(yearly_concentration, group_gini, FALSE)
  axis_names <- c(
    spread_plot[[1]]$scales$get_scales("y")$name,
    spread_plot[[2]]$scales$get_scales("y")$name,
    plot_plain_coverage(national_by_year, FALSE)$scales$get_scales("y")$name
  )
  testthat::expect_false(any(stringr::str_detect(
    axis_names, "Observed|Cohort|Effective|Absolute|Relative")))
  testthat::expect_match(axis_names[1], "0 = all equal")
  testthat::expect_match(axis_names[2], "equally busy")
  testthat::expect_match(axis_names[3], "Medicare\\ssling")
})

testthat::test_that("supplement charts keep the published values", {
  spread_values <- describe_plain_spread(yearly_concentration)
  testthat::expect_equal(round(spread_values$first_gini, 2), 0.27)
  testthat::expect_equal(round(spread_values$last_gini, 2), 0.27)
  testthat::expect_equal(round(spread_values$first_effective), 558)
  testthat::expect_equal(round(spread_values$last_effective), 424)
  coverage <- national_by_year |>
    dplyr::filter(.data$year <= 2023) |>
    dplyr::summarise(share = 100 * sum(.data$cohort_services) /
                       sum(.data$national_services))
  testthat::expect_equal(round(coverage$share, 1), 42.8)
})

testthat::test_that("the supplement charts are written", {
  purrr::walk(c("patchwork", "ragg"), testthat::skip_if_not_installed)
  root <- testthat::test_path("..", "..")
  figure_paths <- make_plain_supplement_figures(
    input_folder = file.path(root, "inputs"),
    table_folder = file.path(root, "tables"),
    figure_folder = file.path(tempdir(), "plain_supplement"),
    show_title = TRUE, verbose = FALSE
  )
  testthat::expect_length(figure_paths, 4)
  testthat::expect_true(all(file.size(figure_paths) > 5000))
})
