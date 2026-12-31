# Tests for R/18_showcase_figures.R. Written before the code.
showcase_repo <- testthat::test_path("..", "..")
read_input <- function(file_name) {
  readr::read_csv(file.path(showcase_repo, "inputs", file_name),
                  show_col_types = FALSE)
}
purrr::walk(list.files(file.path(showcase_repo, "R"), pattern = "^[01].*\\.R$",
                       full.names = TRUE), source)
status_counts <- read_input("tracing_status_dec27.csv")
volume_by_year <- read_annual_specialty_volume(
  file.path(showcase_repo, "inputs", "annual_specialty_volume_with_2024.csv")
)
national_by_year <- readr::read_csv(
  file.path(showcase_repo, "tables", "table_s1_ascertainment_by_year.csv"),
  show_col_types = FALSE
)
risk_ratios <- read_input("risk_ratios_dec27.csv")
urologist_procedures <- read_input("urologist_procedures_dec27.csv")

testthat::test_that("there is one dot for every surgeon followed", {
  surgeon_dots <- build_surgeon_dots(status_counts, verbose = FALSE)
  testthat::expect_equal(nrow(surgeon_dots), 842)
  dot_counts <- dplyr::count(surgeon_dots, .data$physician_group, .data$status)
  testthat::expect_setequal(dot_counts$n, c(78, 232, 88, 253, 160, 31))
  repeated_places <- dplyr::count(surgeon_dots, .data$physician_group,
                                  .data$dot_column, .data$dot_row)
  testthat::expect_true(all(repeated_places$n == 1))
})

testthat::test_that("hall of shame: status counts that do not add up stop", {
  wrong_counts <- dplyr::mutate(status_counts, n_group = .data$n_group + 1)
  testthat::expect_error(build_surgeon_dots(wrong_counts, verbose = FALSE),
                         "add up")
})

testthat::test_that("hall of shame: a count under 11 is never drawn", {
  small_counts <- dplyr::mutate(
    status_counts, n_no_longer_billing = 5,
    n_group = .data$n_slings_visible_again +
      .data$n_billing_without_visible_slings + 5
  )
  testthat::expect_error(build_surgeon_dots(small_counts, verbose = FALSE),
                         "under 11")
  small_procedures <- dplyr::mutate(urologist_procedures, n_2023 = 3)
  testthat::expect_error(
    build_procedure_change(small_procedures, verbose = FALSE), "under 11"
  )
})

testthat::test_that("the iceberg holds every national service", {
  iceberg_parts <- build_iceberg(volume_by_year, national_by_year,
                                 verbose = FALSE)
  yearly_sum <- iceberg_parts |>
    dplyr::summarise(n_services = sum(.data$n_services), .by = "year")
  compared <- dplyr::left_join(yearly_sum, national_by_year, by = "year")
  testthat::expect_equal(compared$n_services, compared$national_services)
  main_years <- dplyr::filter(iceberg_parts, .data$year <= 2023)
  observed_pct <- 100 * sum(
    main_years$n_services[main_years$part != "Not observed"]
  ) / sum(main_years$n_services)
  testthat::expect_equal(round(observed_pct, 1), 42.8)
})

testthat::test_that("the surgeon path matches the paper's counts", {
  surgeon_path <- build_surgeon_path(volume_by_year, verbose = FALSE)
  pick <- function(group, wanted_year) {
    dplyr::filter(surgeon_path, .data$surgeon_group == group,
                  .data$year == wanted_year)
  }
  testthat::expect_equal(pick("Generalists", 2013)$n_surgeons, 357)
  testthat::expect_equal(pick("Generalists", 2023)$n_services, 2992)
  testthat::expect_equal(pick("Urogynecologists", 2013)$n_services, 8749)
  testthat::expect_equal(pick("Urogynecologists", 2023)$n_surgeons, 394)
  testthat::expect_equal(pick("Generalists", 2024)$n_services, 3361)
})

testthat::test_that("procedure percentages match the paper", {
  procedure_change <- build_procedure_change(urologist_procedures,
                                             verbose = FALSE)
  sling_rows <- dplyr::filter(procedure_change, .data$procedure == "Sling")
  testthat::expect_equal(round(sling_rows$pct_active, 2), c(2.39, 0.55))
})

testthat::test_that("risk ratios sit inside their intervals", {
  testthat::expect_true(all(
    risk_ratios$ci_low < risk_ratios$risk_ratio &
      risk_ratios$risk_ratio < risk_ratios$ci_high
  ))
  wrong_ratios <- dplyr::mutate(risk_ratios, ci_low = 5)
  testthat::expect_error(plot_gap_checks(wrong_ratios, verbose = FALSE),
                         "interval")
})

testthat::test_that("all five figures are written as PNG and PDF", {
  figure_folder <- file.path(tempdir(), "showcase")
  figure_paths <- make_showcase_figures(
    input_folder = file.path(showcase_repo, "inputs"),
    table_folder = file.path(showcase_repo, "tables"),
    figure_folder = figure_folder, width_in = 5.2, height_in = 6,
    verbose = FALSE
  )
  testthat::expect_length(figure_paths, 10)
  testthat::expect_true(all(file.size(figure_paths) > 5000))
  testthat::expect_error(
    make_showcase_figures(input_folder = "no_such_folder", verbose = FALSE),
    "no_such_folder"
  )
})
