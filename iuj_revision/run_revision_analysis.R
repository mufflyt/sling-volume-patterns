# Rebuilds every new number, table and figure in the revision.
# From this folder: Rscript run_revision_analysis.R
# The tests run first and stop everything if one fails.
purrr::walk(list.files("R", pattern = "^0.*\\.R$", full.names = TRUE), source)
testthat::test_dir("tests/testthat", reporter = "summary",
                   stop_on_failure = TRUE)

save_table <- function(table_rows, file_name) {
  table_path <- file.path("tables", file_name)
  readr::write_csv(table_rows, table_path)
  log_step("Wrote ", normalizePath(table_path), ", ", nrow(table_rows),
           " rows")
}
save_figure <- function(figure, file_name, width, height) {
  figure_path <- file.path("figures", file_name)
  ggplot2::ggsave(figure_path, figure, width = width, height = height,
                  dpi = 300, bg = "white")
  log_step("Wrote ", normalizePath(figure_path))
}

# Phase 1: read
annual_volume <- read_annual_specialty_volume(
  "inputs/annual_specialty_volume_dec27.csv"
)
annual_concentration <- read_annual_concentration(
  "inputs/annual_concentration_dec27.csv"
)
national_volume <- readr::read_csv(
  "inputs/national_cpt57288_geography_service.csv", show_col_types = FALSE
)
enrollment <- readr::read_csv(
  "inputs/female_ffs_enrollment.csv", show_col_types = FALSE
)

# yearly totals through 2024, from run_2024_update.R
volume_with_2024 <- read_annual_specialty_volume(
  "inputs/annual_specialty_volume_with_2024.csv"
)
cohort_table <- readr::read_csv("inputs/cohort_table_dec27.csv",
                                show_col_types = FALSE)
biller_totals <- readr::read_csv("inputs/biller_totals_dec27.csv",
                                 show_col_types = FALSE)

# Phase 2: ascertainment
ascertainment <- calculate_ascertainment(
  annual_volume, national_volume, enrollment
)
# 2024 is shown in these tables but stays out of the main trends below
ascertainment_with_2024 <- calculate_ascertainment(
  volume_with_2024, national_volume, enrollment
)
save_table(ascertainment_with_2024, "table_s1_ascertainment_by_year.csv")
save_table(bound_urps_share(volume_with_2024, national_volume),
           "table_s2_urps_share_bounds.csv")

# Phase 3: decomposition
decline_parts <- decompose_service_decline(annual_volume, 2013, 2023)
save_table(decline_parts$by_specialty, "table_s3_decomposition_specialty.csv")
save_table(decline_parts$overall, "table_s3_decomposition_overall.csv")

# Phase 4: trends
rate_columns <- c(
  "Study cohort services" = "cohort_services",
  "National services" = "national_services",
  "National beneficiaries" = "national_beneficiaries"
)
fit_all_rates <- function(yearly_rows) {
  rate_columns |>
    purrr::map(function(count_column) {
      fit_rate_trend(dplyr::transmute(
        yearly_rows, year = year, n_services = .data[[count_column]],
        female_ffs_beneficiaries = female_ffs_partB
      ))
    }) |>
    dplyr::bind_rows(.id = "series")
}
save_table(fit_all_rates(ascertainment), "table_2a_rate_trends.csv")
save_table(fit_all_rates(ascertainment_with_2024),
           "table_s8_rate_trends_with_2024.csv")
save_table(fit_share_trends(annual_volume), "table_2b_share_trends.csv")
save_table(fit_share_trends(volume_with_2024),
           "table_s8_share_trends_with_2024.csv")
concentration_trends <- c("gini", "hhi", "effective_surgeons", "top_20_pct",
                          "services_per_surgeon") |>
  purrr::map(function(measure) {
    fit_concentration_trend(annual_concentration, measure)
  }) |>
  dplyr::bind_rows()
biller_trend <- fit_concentration_trend(
  ascertainment, "services_per_national_biller"
)
save_table(dplyr::bind_rows(concentration_trends, biller_trend),
           "table_2c_concentration_trends.csv")

# Phase 5: figures
save_figure(plot_cohort_flow(cohort_table, biller_totals),
            "figure_1_cohort_flow.png", 7.4, 5.2)
save_figure(plot_cohort_flow(cohort_table, biller_totals, plain_names = TRUE),
            "clinical_figure_flow.png", 7.4, 5.2)
save_figure(plot_annual_volume(annual_volume), "figure_2_volume.png", 6.5, 4.2)
save_figure(plot_urps_share(volume_with_2024), "figure_3_urps_share.png", 6.5, 3.9)
save_figure(plot_surgeons_and_gini(annual_volume, annual_concentration),
            "figure_4_surgeons_concentration.png", 8.2, 3.4)
save_figure(plot_surgeons_and_gini(annual_volume, annual_concentration,
                                   plain_names = TRUE),
            "clinical_figure_concentration.png", 8.2, 3.4)
save_figure(plot_ascertainment(ascertainment_with_2024),
            "figure_s1_ascertainment.png", 6.5, 3.8)
save_figure(plot_clinical_volume(annual_volume),
            "clinical_figure_1_volume.png", 6.5, 4.2)
save_figure(plot_clinical_shift(annual_volume),
            "clinical_figure_2_shift.png", 7.6, 3.7)
log_step("Done")
