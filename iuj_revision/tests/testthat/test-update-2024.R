# Written before R/07_update_2024.R. All rows are made up.
source_dir <- testthat::test_path("..", "..", "R")
purrr::walk(
  list.files(source_dir, pattern = "^[01].*\\.R$", full.names = TRUE), source
)
study_repo <- Sys.getenv("SLING_REPO")

make_puf_rows <- function(data_years, n_clinicians = 240) {
  set.seed(57288)
  clinicians <- tibble::tibble(
    Rndrng_NPI = as.character(1000000000 + seq_len(n_clinicians)),
    Rndrng_Prvdr_Type = rep_len(
      c("Obstetrics & Gynecology", "Urology", "Obstetrics & Gynecology",
        "Physician Assistant", "Urology", "Ambulatory Surgical Center"),
      n_clinicians
    ),
    typical_volume = stats::rpois(n_clinicians, 8) + 12
  )
  tidyr::expand_grid(clinicians, puf_year = as.integer(data_years)) |>
    dplyr::mutate(
      Rndrng_Prvdr_Ent_Cd = ifelse(
        Rndrng_Prvdr_Type == "Ambulatory Surgical Center", "O", "I"
      ),
      Rndrng_Prvdr_State_Abrvtn = "CO", HCPCS_Cd = "57288",
      Place_Of_Srvc = "F",
      Tot_Srvcs = pmax(11, typical_volume +
                         stats::rpois(dplyr::n(), 3) - 3),
      Tot_Benes = Tot_Srvcs,
      Avg_Mdcr_Alowd_Amt = dplyr::case_when(
        Rndrng_Prvdr_Type == "Physician Assistant" ~ 80,
        Rndrng_NPI == "1000000002" & puf_year == 2023 ~ 90,
        TRUE ~ 640
      )
    ) |>
    dplyr::select(-typical_volume)
}

write_fake_inputs <- function() {
  input_folder <- tempfile("sling_inputs")
  dir.create(input_folder)
  path_in <- function(file_name) file.path(input_folder, file_name)
  saveRDS(make_puf_rows(2013:2023), path_in("puf_merged.rds"))
  rows_2024 <- make_puf_rows(2024) |> dplyr::select(-puf_year)
  readr::write_csv(
    dplyr::bind_rows(rows_2024,
                     dplyr::mutate(rows_2024, HCPCS_Cd = "99213")),
    path_in("PHY_R26_P05_V10_D24_Prov_Svc.csv")
  )
  obgyn_ids <- as.character(1000000000 + seq(1, 240, 6))
  readr::write_csv(tibble::tibble(
    npi = obgyn_ids,
    subspecialty = rep_len(
      c("Female Pelvic Medicine and Reconstructive Surgery", NA), 40
    ),
    match_strategy = rep_len(c("exact npi", "name and state"), 40)
  ), path_in("abog.csv"))
  readr::write_csv(
    tibble::tibble(npi = as.character(1000000000 + seq(2, 240, 12))),
    path_in("abu.csv")
  )
  readr::write_csv(tibble::tibble(
    npi = obgyn_ids[seq(1, 40, 2)], subspecialty = "URPS",
    cert_year = rep_len(c(2013L, 2018L), 20)
  ), path_in("certyear.csv"))
  list(
    repo = study_repo, cache = path_in("puf_merged.rds"),
    raw_folder = input_folder, abog = path_in("abog.csv"),
    abu = path_in("abu.csv"), certyear = path_in("certyear.csv"),
    work_folder = path_in("work"), tables_folder = path_in("tables")
  )
}

testthat::test_that("a missing roster stops the check and is named", {
  fake_inputs <- write_fake_inputs()
  fake_inputs$repo <- tempdir()
  file.remove(fake_inputs$abu)
  testthat::expect_error(
    check_update_inputs(fake_inputs, verbose = FALSE), "ABU"
  )
})

testthat::test_that("Hall of Shame: a roster with repeated NPIs is reported", {
  fake_inputs <- write_fake_inputs()
  shame_roster <- readr::read_csv(fake_inputs$abu, show_col_types = FALSE)
  readr::write_csv(dplyr::bind_rows(shame_roster, shame_roster),
                   fake_inputs$abu)
  roster_counts <- count_roster(fake_inputs$abu, "ABU", verbose = FALSE)
  testthat::expect_equal(roster_counts$n_rows, 40)
  testthat::expect_equal(roster_counts$n_npis, 20)
})

testthat::test_that("the 2024 reader keeps only code 57288", {
  fake_inputs <- write_fake_inputs()
  sling_rows <- read_new_year(
    fake_inputs$raw_folder, 2024, "57288", verbose = FALSE
  )
  testthat::expect_equal(nrow(sling_rows), 240)
  testthat::expect_true(all(sling_rows$puf_year == 2024))
  testthat::expect_type(sling_rows$Rndrng_NPI, "character")
})

testthat::test_that("Hall of Shame: a blank entity code counts as a person", {
  fake_inputs <- write_fake_inputs()
  blank_code_rows <- readRDS(fake_inputs$cache) |>
    dplyr::mutate(Rndrng_Prvdr_Ent_Cd = dplyr::na_if(Rndrng_Prvdr_Ent_Cd, "I"))
  saveRDS(blank_code_rows, fake_inputs$cache)
  cached_rows <- read_cached_rows(fake_inputs$cache, verbose = FALSE)
  testthat::expect_setequal(cached_rows$Rndrng_Prvdr_Ent_Cd, c("I", "O"))
})

testthat::test_that("identifiers that are not aggregates never reach a table", {
  leaky_table <- tibble::tibble(year = 2024, code = "1234567890")
  testthat::expect_error(
    write_aggregate(leaky_table, "leaky.csv", tempdir(), FALSE), "NPI"
  )
})

testthat::test_that("the full update runs through the study's own code", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake_inputs <- write_fake_inputs()
  check_update_inputs(fake_inputs, verbose = FALSE)
  update_tables <- run_sling_update(
    fake_inputs, "full", published_volume = NULL, verbose = FALSE
  )
  yearly <- update_tables$annual_specialty_volume
  testthat::expect_setequal(yearly$Year, 2013:2024)
  testthat::expect_equal(nrow(dplyr::distinct(yearly, Year, Specialty)),
                         nrow(yearly))
  # the organizations and physician assistants are outside the cohort
  testthat::expect_equal(
    sum(yearly$`Total slings`),
    sum(update_tables$table_1$n_services)
  )
  testthat::expect_true(all(
    c("Organization", "Other individual clinician") %in%
      update_tables$biller_types$biller_type
  ))
  # certification-gated share can never exceed the fixed share
  gated <- update_tables$urps_share_by_scenario
  testthat::expect_equal(nrow(gated), 12)
  testthat::expect_true(all(
    gated$certification_gated_pct <= gated$fixed_membership_pct + 1e-8
  ))
  # the roster's own match column is tabulated
  testthat::expect_setequal(
    dplyr::filter(update_tables$linkage_methods, roster == "ABOG")$method,
    c("exact npi", "name and state")
  )
  # one planted assistant row
  assistants <- update_tables$assistant_sensitivity
  testthat::expect_equal(sum(assistants$n_rows_removed), 1)
  testthat::expect_true(file.exists(
    file.path(fake_inputs$tables_folder, "annual_specialty_volume.csv")
  ))
  # the files this writes can be read by the main analysis
  testthat::expect_equal(
    nrow(read_annual_specialty_volume(
      file.path(fake_inputs$tables_folder, "annual_specialty_volume.csv"),
      FALSE
    )), nrow(yearly)
  )
  testthat::expect_equal(
    nrow(read_annual_concentration(
      file.path(fake_inputs$tables_folder, "annual_concentration.csv"), FALSE
    )), 12
  )
})

testthat::test_that("the trial uses 100 clinicians and skips the models", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  trial_tables <- run_sling_update(
    write_fake_inputs(), "trial", published_volume = NULL, verbose = FALSE
  )
  testthat::expect_null(trial_tables$gee_estimates)
  testthat::expect_lte(sum(trial_tables$biller_types$n_billers[
    trial_tables$biller_types$year == 2024
  ]), 100)
})

testthat::test_that("a cohort far from the published totals stops the run", {
  rebuilt <- tibble::tibble(Year = 2013, Specialty = "Urology",
                            `Total slings` = 80, `N providers` = 4)
  published <- tibble::tibble(year = 2013L, specialty = "Urology",
                              n_services = 100, n_surgeons = 5)
  testthat::expect_error(
    compare_with_published(rebuilt, published, 2, 2013:2017, FALSE), "published"
  )
  close_match <- compare_with_published(
    dplyr::mutate(rebuilt, `Total slings` = 99), published, 2, 2013:2017, FALSE
  )
  testthat::expect_equal(close_match$services_difference, -1)
})
