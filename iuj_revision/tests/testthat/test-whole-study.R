# Written before R/13_whole_study.R. All physician rows are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")

testthat::test_that("the study's named values become one flat table", {
  value_rows <- flatten_study_values(list(
    analytic_procs = 1200, gee_urology = "0.70 (0.58-0.84)",
    urps_trend = list(s13 = 58.6, s23 = 75.4), has_nb = TRUE, empty = NULL
  ))
  testthat::expect_equal(
    value_rows$value_name,
    c("analytic_procs", "gee_urology", "urps_trend.s13", "urps_trend.s23",
      "has_nb")
  )
  testthat::expect_equal(value_rows$value[1:3], c("1200", "0.70 (0.58-0.84)",
                                                  "58.6"))
})

make_study_inputs <- function() {
  set.seed(57288)
  input_folder <- tempfile("whole_study")
  dir.create(input_folder)
  path_in <- function(...) file.path(input_folder, ...)
  physicians <- tibble::tibble(
    number = 1:360,
    Rndrng_NPI = as.character(1000000000 + number * 2000003),
    Rndrng_Prvdr_Type = rep_len(
      c("Obstetrics & Gynecology", "Urology", "Obstetrics & Gynecology",
        "Physician Assistant", "Urology", "Ambulatory Surgical Center"), 360
    ),
    Rndrng_Prvdr_State_Abrvtn = rep_len(c("CO", "WY", "TX", "NY"), 360),
    first_year = rep_len(c(2013, 2013, 2013, 2016, 2013), 360),
    last_year = rep_len(c(2023, 2023, 2017, 2023, 2023, 2021, 2023), 360),
    typical_volume = 12 + stats::rnbinom(360, mu = 8, size = 2)
  )
  sling_rows <- tidyr::expand_grid(physicians, puf_year = 2013:2023) |>
    dplyr::filter(puf_year >= first_year, puf_year <= last_year) |>
    dplyr::mutate(
      Rndrng_Prvdr_Ent_Cd = ifelse(
        Rndrng_Prvdr_Type == "Ambulatory Surgical Center", "O", "I"
      ),
      HCPCS_Cd = "57288", Place_Of_Srvc = "F",
      Tot_Srvcs = pmax(11, typical_volume + stats::rpois(dplyr::n(), 4) - 4),
      Tot_Benes = Tot_Srvcs, Avg_Mdcr_Alowd_Amt = 640
    )
  saveRDS(dplyr::select(sling_rows, -c("number", "first_year", "last_year",
                                       "typical_volume")),
          path_in("puf_merged.rds"))
  gynecologists <- dplyr::filter(physicians,
                                 stringr::str_detect(Rndrng_Prvdr_Type, "Obst"))
  readr::write_csv(tibble::tibble(
    npi = gynecologists$Rndrng_NPI,
    subspecialty = rep_len(
      c("Female Pelvic Medicine and Reconstructive Surgery", NA,
        "Female Pelvic Medicine and Reconstructive Surgery", NA, NA, NA, NA,
        NA, NA, NA, "MIG"), nrow(gynecologists)
    )
  ), path_in("abog.csv"))
  readr::write_csv(tibble::tibble(
    npi = physicians$Rndrng_NPI[seq(2, 360, 12)]
  ), path_in("abu.csv"))
  readr::write_csv(tibble::tibble(
    npi = gynecologists$Rndrng_NPI[seq(1, 120, 11)], subspecialty = "URPS",
    cert_year = rep_len(c(2013L, 2018L), 11)
  ), path_in("certyear.csv"))
  list(
    paths = list(
      repo = study_repo, cache = path_in("puf_merged.rds"),
      abog = path_in("abog.csv"), abu = path_in("abu.csv"),
      certyear = path_in("certyear.csv"), work_folder = path_in("work"),
      tables_folder = path_in("tables")
    ),
    cms_counts = dplyr::count(sling_rows, year = puf_year,
                              name = "cms_sling_rows")
  )
}

testthat::test_that("the study's own manuscript code reruns on the cache", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_study_inputs()
  repo_before <- system2("git", c("-C", study_repo, "status", "--short"),
                         stdout = TRUE)
  whole_study <- run_whole_study(study$paths, "full", NULL, study$cms_counts,
                                 verbose = FALSE)
  study_values <- whole_study$manuscript_values
  value_of <- function(name) {
    study_values$value[study_values$value_name == name]
  }
  yearly <- whole_study$annual_specialty_volume
  # one cohort: the study's text values and the yearly tables must agree
  testthat::expect_equal(as.numeric(value_of("analytic_procs")),
                         sum(yearly$`Total slings`))
  testthat::expect_equal(as.numeric(value_of("surg_2023")),
                         sum(yearly$`N providers`[yearly$Year == 2023]))
  testthat::expect_true(value_of("rate_2013") != "")
  # the dates check uses its own share, which must be the study's share
  gated_share <- whole_study$urps_share_by_scenario
  testthat::expect_equal(
    as.numeric(value_of("ct_urps_s13")),
    round(gated_share$certification_gated_pct[gated_share$year == 2013], 1)
  )
  testthat::expect_equal(
    as.numeric(value_of("ct_urps_s23")),
    round(gated_share$certification_gated_pct[gated_share$year == 2023], 1)
  )
  study_folder <- file.path(study$paths$tables_folder, "whole_study")
  testthat::expect_true(all(file.exists(file.path(study_folder, c(
    "manuscript_values.csv", "manuscript_t1.csv", "manuscript_t3.csv",
    "annual_concentration.csv", "gee_estimates.csv",
    "urps_share_by_scenario.csv"
  )))))
  # no physician number in any file that may leave the computer
  written <- list.files(study_folder, full.names = TRUE) |>
    purrr::map(readr::read_file) |>
    paste(collapse = "\n")
  testthat::expect_false(any(stringr::str_detect(
    written, readRDS(study$paths$cache)$Rndrng_NPI[1:200]
  )))
  # the study's folder is read, never changed
  testthat::expect_identical(
    system2("git", c("-C", study_repo, "status", "--short"), stdout = TRUE),
    repo_before
  )
})

testthat::test_that("an incomplete year stops the whole study", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_study_inputs()
  study$cms_counts$cms_sling_rows[11] <- 900
  testthat::expect_error(
    run_whole_study(study$paths, "full", NULL, study$cms_counts, FALSE),
    "2023"
  )
  testthat::expect_false(dir.exists(file.path(study$paths$tables_folder,
                                              "whole_study")))
})

testthat::test_that("the trial writes apart from the full tables", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_study_inputs()
  trial_tables <- run_whole_study(study$paths, "trial", NULL,
                                  study$cms_counts, FALSE)
  testthat::expect_null(trial_tables$manuscript_values)
  testthat::expect_true(file.exists(file.path(
    study$paths$tables_folder, "whole_study", "trial", "table_1.csv"
  )))
  testthat::expect_false(file.exists(file.path(
    study$paths$tables_folder, "whole_study", "table_1.csv"
  )))
})

testthat::test_that("without certification dates only those values are left out", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_study_inputs()
  dated_tables <- run_whole_study(study$paths, "full", NULL, study$cms_counts,
                                  FALSE)
  unlink(study$paths$certyear)
  unlink(file.path(study$paths$tables_folder, "whole_study"), recursive = TRUE)
  undated_tables <- run_whole_study(study$paths, "full", NULL,
                                    study$cms_counts, FALSE)
  is_dated <- function(value_rows) {
    stringr::str_starts(value_rows$value_name, "ct_")
  }
  dated_values <- dated_tables$manuscript_values
  undated_values <- undated_tables$manuscript_values
  testthat::expect_equal(sum(is_dated(undated_values)), 6)
  testthat::expect_true(all(
    undated_values$value[is_dated(undated_values)] == "not rerun"
  ))
  # every other value and table is the same
  testthat::expect_equal(undated_values[!is_dated(undated_values), ],
                         dated_values[!is_dated(dated_values), ])
  gated_rows <- stringr::str_detect(undated_tables$manuscript_t4$Analysis,
                                    "Certification-gated")
  testthat::expect_equal(sum(gated_rows), 2)
  testthat::expect_true(all(
    unlist(undated_tables$manuscript_t4[gated_rows, -1]) == "not rerun"
  ))
  testthat::expect_equal(undated_tables$manuscript_t4[!gated_rows, ],
                         dated_tables$manuscript_t4[!gated_rows, ])
  testthat::expect_null(undated_tables$urps_share_by_scenario)
  testthat::expect_false(file.exists(file.path(
    study$paths$tables_folder, "whole_study", "urps_share_by_scenario.csv"
  )))
  testthat::expect_no_error(run_whole_study(study$paths, "trial", NULL,
                                            study$cms_counts, FALSE))
})
