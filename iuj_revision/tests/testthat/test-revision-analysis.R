# Written before the functions. Published values are golden checks.
source_dir <- testthat::test_path("..", "..", "R")
purrr::walk(
  list.files(source_dir, pattern = "^0.*\\.R$", full.names = TRUE), source
)
project_dir <- testthat::test_path("..", "..")
input_path <- function(file_name) file.path(project_dir, "inputs", file_name)
fixture_path <- function(file_name) testthat::test_path("fixtures", file_name)

annual_volume <- read_annual_specialty_volume(
  input_path("annual_specialty_volume_aug18.csv"), verbose = FALSE
)
national_volume <- readr::read_csv(
  input_path("national_cpt57288_geography_service.csv"), show_col_types = FALSE
)
enrollment <- readr::read_csv(
  input_path("female_ffs_enrollment.csv"), show_col_types = FALSE
)
toy_volume <- tibble::tribble(
  ~year, ~specialty, ~n_services, ~n_surgeons,
  2013L, "URPS (OB/GYN)", 100, 10,
  2013L, "Urology", 100, 10,
  2023L, "URPS (OB/GYN)", 120, 10,
  2023L, "Urology", 40, 4
)

testthat::test_that("annual tables reproduce the published cohort totals", {
  testthat::expect_equal(nrow(annual_volume), 55L)
  testthat::expect_equal(sum(annual_volume$n_services), 129517)
  yearly_services <- annual_volume |>
    dplyr::summarise(n_services = sum(n_services), .by = year)
  testthat::expect_equal(
    dplyr::filter(yearly_services, year == 2013)$n_services, 14939
  )
  testthat::expect_equal(
    dplyr::filter(yearly_services, year == 2023)$n_services, 10349
  )
})

testthat::test_that("Hall of Shame: padded and comma numbers parse", {
  shame_file <- tempfile(fileext = ".csv")
  writeLines(c(
    "Year,Specialty,Total slings,N providers,Median annual volume,% x",
    '2013,MIGS,   35,  3,12,0.2%', '2013,Urology,"3,563",211,15,23.9%'
  ), shame_file)
  parsed <- read_annual_specialty_volume(shame_file, verbose = FALSE)
  testthat::expect_equal(parsed$n_services, c(35, 3563))
})

testthat::test_that("Hall of Shame: duplicated year rows fail loudly", {
  duplicated_rows <- readr::read_csv(
    fixture_path("duplicate_year_place_hall_of_shame.csv"),
    show_col_types = FALSE
  )
  testthat::expect_error(
    calculate_ascertainment(
      annual_volume, duplicated_rows, enrollment, verbose = FALSE
    ),
    "duplicate"
  )
  testthat::expect_error(
    decompose_service_decline(
      dplyr::bind_rows(toy_volume, toy_volume), 2013, 2023, verbose = FALSE
    ),
    "duplicate"
  )
})

testthat::test_that("missing columns, NA and empty input fail loudly", {
  testthat::expect_error(
    decompose_service_decline(
      dplyr::select(toy_volume, -n_surgeons), 2013, 2023, verbose = FALSE
    ), "n_surgeons"
  )
  testthat::expect_error(
    decompose_service_decline(
      dplyr::mutate(toy_volume, n_services = NA_real_), 2013, 2023,
      verbose = FALSE
    ), "missing"
  )
  testthat::expect_error(
    decompose_service_decline(toy_volume[0, ], 2013, 2023, verbose = FALSE)
  )
  testthat::expect_error(
    decompose_service_decline(toy_volume, 2013, 2024, verbose = FALSE), "2024"
  )
})

testthat::test_that("ascertainment never exceeds 100% and keeps one row a year", {
  ascertainment <- calculate_ascertainment(
    annual_volume, national_volume, enrollment, verbose = FALSE
  )
  testthat::expect_equal(ascertainment$year, 2013:2023)
  testthat::expect_true(all(ascertainment$pct_national_services < 100))
  # Hall of Shame: services were once divided by patients
  testthat::expect_false("pct_national_beneficiaries" %in%
                           names(ascertainment))
  testthat::expect_equal(
    ascertainment$pct_national_services[1], 100 * 14939 / 37248
  )
})

testthat::test_that("URPS share bounds bracket the observed share", {
  share_bounds <- bound_urps_share(
    annual_volume, national_volume, verbose = FALSE
  )
  testthat::expect_true(all(
    share_bounds$urps_share_lower <= share_bounds$urps_share_observed &
      share_bounds$urps_share_observed <= share_bounds$urps_share_upper
  ))
})

testthat::test_that("Hall of Shame: bounds compare services with services", {
  complete_volume <- read_annual_specialty_volume(
    input_path("annual_specialty_volume_dec27.csv"), verbose = FALSE
  )
  share_bounds <- bound_urps_share(
    complete_volume, national_volume, verbose = FALSE
  )
  # by hand for 2023: 8,953 URPS, 11,945 cohort, 25,944 national services
  testthat::expect_equal(share_bounds$urps_share_lower[11],
                         100 * 8953 / 25944)
  testthat::expect_equal(share_bounds$urps_share_upper[11],
                         100 * (8953 + 25944 - 11945) / 25944)
  testthat::expect_error(
    bound_urps_share(annual_volume, national_volume, "n_beneficiaries",
                     verbose = FALSE), "services"
  )
})

testthat::test_that("2024 has a rate, and the main analysis ignores it", {
  volume_with_2024 <- read_annual_specialty_volume(
    input_path("annual_specialty_volume_with_2024.csv"), verbose = FALSE
  )
  with_2024 <- calculate_ascertainment(
    volume_with_2024, national_volume, enrollment, verbose = FALSE
  )
  testthat::expect_equal(with_2024$year, 2013:2024)
  testthat::expect_equal(with_2024$cohort_rate_per_100k[12],
                         1e5 * 11726 / 15289419)
  testthat::expect_equal(
    dplyr::filter(with_2024, year <= 2023),
    calculate_ascertainment(
      read_annual_specialty_volume(
        input_path("annual_specialty_volume_dec27.csv"), verbose = FALSE
      ), national_volume, enrollment, verbose = FALSE
    )
  )
})

testthat::test_that("bounds collapse to the observed share when all is seen", {
  fully_seen <- tibble::tibble(
    year = c(2013L, 2023L), place_of_service = "F",
    n_rendering_providers = c(20, 14), n_beneficiaries = c(200, 160),
    n_services = c(200, 160)
  )
  share_bounds <- bound_urps_share(
    toy_volume, fully_seen, "n_services", verbose = FALSE
  )
  testthat::expect_equal(share_bounds$urps_share_lower, c(50, 75))
  testthat::expect_equal(share_bounds$urps_share_upper, c(50, 75))
})

testthat::test_that("decomposition is exact by hand and for the cohort", {
  toy_parts <- decompose_service_decline(
    toy_volume, 2013, 2023, verbose = FALSE
  )
  urology_part <- dplyr::filter(toy_parts$by_specialty, specialty == "Urology")
  # 10 -> 4 surgeons at 10 services each: all of the change is surgeons
  testthat::expect_equal(urology_part$due_to_surgeon_count, -60)
  testthat::expect_equal(urology_part$due_to_volume_per_surgeon, 0)

  cohort_parts <- decompose_service_decline(
    annual_volume, 2013, 2023, verbose = FALSE
  )
  testthat::expect_equal(sum(cohort_parts$by_specialty$change_services), -4590)
  testthat::expect_equal(
    cohort_parts$by_specialty$due_to_surgeon_count +
      cohort_parts$by_specialty$due_to_volume_per_surgeon,
    cohort_parts$by_specialty$change_services
  )
  testthat::expect_equal(sum(cohort_parts$overall$services_change), -4590)
})

testthat::test_that("swapping the years flips the sign (time reversal)", {
  forward <- decompose_service_decline(annual_volume, 2013, 2023, FALSE)
  backward <- decompose_service_decline(annual_volume, 2023, 2013, FALSE)
  testthat::expect_equal(
    forward$overall$services_change, -backward$overall$services_change
  )
})

testthat::test_that("Hall of Shame: rate CI and P value agree", {
  shame_counts <- readr::read_csv(
    fixture_path("interval_p_mismatch_hall_of_shame.csv"),
    show_col_types = FALSE
  )
  rate_trend <- fit_rate_trend(shame_counts, 2020, 0.95, verbose = FALSE)
  # the published point estimate and P value are unchanged
  testthat::expect_equal(round(rate_trend$rate_ratio, 3), 0.976)
  testthat::expect_equal(round(rate_trend$p_value, 3), 0.060)
  testthat::expect_equal(round(rate_trend$modeled_decade_change_pct, 1), -21.7)
  testthat::expect_equal(round(rate_trend$endpoint_change_pct, 1), -18.8)
  # P > 0.05 must go with an interval that includes 1
  testthat::expect_identical(
    rate_trend$p_value < 0.05,
    rate_trend$conf_low > 1 | rate_trend$conf_high < 1
  )
})

testthat::test_that("share trends reproduce the published slope", {
  share_trends <- fit_share_trends(annual_volume, 0.95, verbose = FALSE)
  all_urps <- dplyr::filter(share_trends, share_group == "URPS, all pathways")
  testthat::expect_equal(round(all_urps$ols_slope_pp, 2), 1.59)
  testthat::expect_equal(round(all_urps$first_share_pct, 1), 58.6)
  testthat::expect_equal(round(all_urps$last_share_pct, 1), 75.4)
  testthat::expect_true(all(
    (share_trends$ols_p < 0.05) ==
      (share_trends$ols_low > 0 | share_trends$ols_high < 0)
  ))
  testthat::expect_true(all(
    (share_trends$odds_ratio_p < 0.05) ==
      (share_trends$odds_ratio_low > 1 | share_trends$odds_ratio_high < 1)
  ))
})

testthat::test_that("concentration trends report an interval", {
  concentration <- read_annual_concentration(
    input_path("annual_concentration_aug18.csv"), verbose = FALSE
  )
  gini_trend <- fit_concentration_trend(concentration, "gini", 0.95, FALSE)
  testthat::expect_true(gini_trend$conf_low < 0 && gini_trend$conf_high > 0)
  # published P is 0.648 from unrounded values; the CSV holds 3 decimals
  testthat::expect_equal(gini_trend$p_value, 0.648, tolerance = 0.06)
  hhi_trend <- fit_concentration_trend(concentration, "hhi", 0.95, FALSE)
  testthat::expect_equal(round(hhi_trend$p_value, 3), 0.003)
})

testthat::test_that("inputs are not modified and logging can be turned off", {
  before <- toy_volume
  testthat::expect_silent(
    decompose_service_decline(toy_volume, 2013, 2023, verbose = FALSE)
  )
  testthat::expect_message(
    decompose_service_decline(toy_volume, 2013, 2023, verbose = TRUE)
  )
  testthat::expect_identical(before, toy_volume)
})

# ---- helpers for the full rerun, which needs the certification rosters ----
toy_puf <- tibble::tribble(
  ~Rndrng_NPI, ~Rndrng_Prvdr_Ent_Cd, ~Rndrng_Prvdr_Type, ~puf_year,
  ~Place_Of_Srvc, ~Tot_Srvcs, ~Avg_Mdcr_Alowd_Amt,
  "1", "I", "Obstetrics & Gynecology", 2023, "F", 30, 640,
  "2", "I", "Obstetrics & Gynecology", 2023, "F", 20, 660,
  "3", "I", "Urology", 2023, "F", 15, 90,
  "4", "I", "Physician Assistant", 2023, "F", 25, 80,
  "5", "O", "Ambulatory Surgical Center", 2023, "F", 60, 1500,
  "6", "I", "Urology", 2023, "F", 12, 330
)

testthat::test_that("Hall of Shame: the 2024 CMS file name is found", {
  raw_folder <- tempfile("raw")
  dir.create(raw_folder)
  file.create(file.path(raw_folder, "MUP_PHY_R25_P05_V20_D23_Prov_Svc.csv"))
  file.create(file.path(raw_folder, "PHY_R26_P05_V10_D24_Prov_Svc.csv"))
  testthat::expect_equal(
    basename(find_puf_file(raw_folder, 2024, verbose = FALSE)),
    "PHY_R26_P05_V10_D24_Prov_Svc.csv"
  )
  testthat::expect_equal(
    basename(find_puf_file(raw_folder, 2023, verbose = FALSE)),
    "MUP_PHY_R25_P05_V20_D23_Prov_Svc.csv"
  )
  testthat::expect_error(
    find_puf_file(raw_folder, 2022, verbose = FALSE), "2022"
  )
})

testthat::test_that("likely assistants are flagged, reduced fees are not", {
  flagged <- flag_likely_assistants(toy_puf, 0.25, verbose = FALSE)
  testthat::expect_equal(nrow(flagged), nrow(toy_puf))
  testthat::expect_equal(
    flagged$Rndrng_NPI[flagged$is_likely_assistant], c("3", "4")
  )
})

testthat::test_that("excluded billers are counted with their services", {
  biller_summary <- summarise_biller_types(toy_puf, verbose = FALSE)
  testthat::expect_equal(sum(biller_summary$n_services), 162)
  testthat::expect_equal(
    dplyr::filter(biller_summary, biller_type == "Organization")$n_services, 60
  )
  testthat::expect_equal(
    dplyr::filter(
      biller_summary, biller_type == "Other individual clinician"
    )$n_services, 25
  )
})

cohort_table <- readr::read_csv(input_path("cohort_table_dec27.csv"),
                                show_col_types = FALSE)
biller_totals <- readr::read_csv(input_path("biller_totals_dec27.csv"),
                                 show_col_types = FALSE)

testthat::test_that("the corrected inputs agree with each other", {
  corrected <- read_annual_specialty_volume(
    input_path("annual_specialty_volume_dec27.csv"), verbose = FALSE
  )
  with_2024 <- read_annual_specialty_volume(
    input_path("annual_specialty_volume_with_2024.csv"), verbose = FALSE
  )
  corrected_concentration <- read_annual_concentration(
    input_path("annual_concentration_dec27.csv"), verbose = FALSE
  )
  testthat::expect_equal(sum(corrected$n_services), 139296)
  testthat::expect_equal(sum(cohort_table$n_services), 139296)
  testthat::expect_equal(sum(cohort_table$n_physician_years),
                         sum(corrected$n_surgeons))
  testthat::expect_equal(dplyr::filter(with_2024, year <= 2023), corrected)
  yearly <- dplyr::summarise(corrected, n_services = sum(n_services),
                             n_surgeons = sum(n_surgeons), .by = "year")
  testthat::expect_equal(corrected_concentration$n_services,
                         yearly$n_services)
  testthat::expect_equal(corrected_concentration$n_surgeons,
                         yearly$n_surgeons)
  # every sling service in Medicare's file is in exactly one group
  testthat::expect_equal(sum(biller_totals$n_services), 161592)
})

testthat::test_that("the flow figure stops if its totals disagree", {
  flow_boxes <- build_flow_boxes(cohort_table, biller_totals, FALSE)
  testthat::expect_equal(nrow(flow_boxes), 9)
  testthat::expect_true(any(stringr::str_detect(
    flow_boxes$box_text, "1,507 physicians\\n6,539 physician-years"
  )))
  cohort_table$n_services[1] <- 1
  testthat::expect_error(build_flow_boxes(cohort_table, biller_totals, FALSE),
                         "disagree")
})

testthat::test_that("figures build from the published tables", {
  figure_list <- list(
    plot_cohort_flow(cohort_table, biller_totals, verbose = FALSE),
    plot_annual_volume(annual_volume, verbose = FALSE),
    plot_urps_share(annual_volume, verbose = FALSE)
  )
  purrr::walk(figure_list, function(figure) {
    testthat::expect_true(ggplot2::is.ggplot(figure))
  })
})

testthat::test_that("the clinical figures build and keep every service", {
  clinical_groups <- label_clinical_groups(annual_volume)
  testthat::expect_equal(sum(clinical_groups$n_services), 129517)
  testthat::expect_true(ggplot2::is.ggplot(
    plot_clinical_volume(annual_volume, verbose = FALSE)
  ))
  testthat::expect_s3_class(
    plot_clinical_shift(annual_volume, verbose = FALSE), "patchwork"
  )
})

testthat::test_that("the flow figure can use the plain group names", {
  plain_boxes <- build_flow_boxes(cohort_table, biller_totals, verbose = FALSE,
                                  plain_names = TRUE)
  usual_boxes <- build_flow_boxes(cohort_table, biller_totals, verbose = FALSE)
  testthat::expect_false(any(grepl("URPS|MIGS", plain_boxes$box_text)))
  testthat::expect_true(any(grepl("URPS", usual_boxes$box_text)))
  digits_only <- function(box_text) gsub("[^0-9]", "", box_text)
  testthat::expect_equal(digits_only(plain_boxes$box_text),
                         digits_only(usual_boxes$box_text))
})

testthat::test_that("the concentration figure can use the plain names", {
  small_concentration <- tibble::tibble(
    year = 2013:2015, gini = c(0.27, 0.26, 0.27),
    effective_surgeons = c(558, 484, 447)
  )
  plain_figure <- plot_surgeons_and_gini(annual_volume, small_concentration,
                                         verbose = FALSE, plain_names = TRUE)
  plain_groups <- unique(plain_figure[[1]]$data$surgeon_group)
  testthat::expect_setequal(plain_groups, c("Urogynecologists", "Generalists"))
  usual_figure <- plot_surgeons_and_gini(annual_volume, small_concentration,
                                         verbose = FALSE)
  testthat::expect_setequal(unique(usual_figure[[1]]$data$surgeon_group),
                            c("URPS", "Non-URPS"))
})
