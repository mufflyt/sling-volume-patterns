# The county check from files to tables. Everyone and every county is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")
national_path <- testthat::test_path("..", "..", "tables",
                                     "table_s1_ascertainment_by_year.csv")

write_county_inputs <- function() {
  input_folder <- tempfile("county_run")
  dir.create(input_folder)
  path_in <- function(file_name) file.path(input_folder, file_name)
  set.seed(57288)
  people <- tibble::tibble(
    position = 1:240, Rndrng_NPI = as.character(1000000000 + position),
    is_obgyn = position %% 2 == 1, is_certified = position <= 120,
    zip = ifelse(is_certified, "02139", "80204")
  )
  sling_rows <- tidyr::expand_grid(people, puf_year = 2013:2023) |>
    dplyr::mutate(n_seen = stats::rpois(
      dplyr::n(), ifelse(.data$is_certified, 24, 14)
    ) - ifelse(.data$is_certified, 0, (.data$puf_year - 2013) / 3)) |>
    dplyr::filter(.data$n_seen >= 11) |>
    dplyr::transmute(
      .data$Rndrng_NPI,
      Rndrng_Prvdr_Type = ifelse(.data$is_obgyn, "Obstetrics & Gynecology",
                                 "Urology"),
      Rndrng_Prvdr_Ent_Cd = "I", Rndrng_Prvdr_State_Abrvtn = "CO",
      HCPCS_Cd = "57288", Place_Of_Srvc = "F",
      Tot_Benes = floor(.data$n_seen), Tot_Srvcs = floor(.data$n_seen) + 1,
      Avg_Mdcr_Alowd_Amt = 640, .data$puf_year
    )
  saveRDS(sling_rows, path_in("puf_merged.rds"))
  certified <- dplyr::filter(people, .data$is_certified)
  readr::write_csv(tibble::tibble(
    npi = certified$Rndrng_NPI[certified$is_obgyn],
    subspecialty = "Female Pelvic Medicine and Reconstructive Surgery"
  ), path_in("abog.csv"))
  readr::write_csv(
    tibble::tibble(npi = certified$Rndrng_NPI[!certified$is_obgyn]),
    path_in("abu.csv")
  )
  county_folder <- path_in("county_files")
  dir.create(county_folder)
  write_year <- function(year, enrolled) {
    csv_path <- path_in(paste0("State_County_", year, ".csv"))
    writeLines(c("State Name,FIPS,Eligibles,Enrolled,Penetration",
                 paste0("Massachusetts,25017,1000,", enrolled[1], ","),
                 paste0("Colorado,8031,1000,", enrolled[2], ",")), csv_path)
    utils::zip(file.path(county_folder, paste0("plans_", year, ".zip")),
               csv_path, flags = "-jq")
  }
  write_year(2013, c(300, 300))
  write_year(2023, c(480, 560))
  writeLines(c("GEOID_ZCTA5_20|GEOID_COUNTY_20|AREALAND_PART",
               "02139|25017|10", "80204|08031|10"),
             file.path(county_folder, "zip_areas.txt"))
  list(
    paths = list(
      repo = study_repo, cache = path_in("puf_merged.rds"),
      abog = path_in("abog.csv"), abu = path_in("abu.csv"),
      work_folder = path_in("work"), tables_folder = path_in("tables"),
      medicare_database = path_in("medicare.duckdb")
    ),
    county_folder = county_folder,
    zips = dplyr::select(people, "Rndrng_NPI", "zip"),
    totals = c(dplyr::n_distinct(sling_rows$Rndrng_NPI),
               sum(sling_rows$Tot_Srvcs))
  )
}

testthat::test_that("trial and full write group tables only", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_county_inputs()
  # the database step has its own test, so here it hands back the ZIP codes
  original_reader <- read_surgeon_zips
  on.exit(assign("read_surgeon_zips", original_reader, envir = globalenv()))
  assign("read_surgeon_zips", function(...) fake$zips, envir = globalenv())
  environment(run_county_plans) <- globalenv()
  run_step <- function(step, rise = 0, equal = c(0, 0)) {
    run_county_plans(fake$paths, fake$county_folder, step,
                     ascertainment_path = national_path,
                     known_totals = fake$totals, known_rise = rise,
                     known_equal_pct = equal, n_resamples = 5, seed = 57288,
                     verbose = FALSE)
  }
  testthat::expect_null(run_step("check"))
  testthat::expect_false(dir.exists(fake$paths$tables_folder))
  run_step("trial")
  trial_folder <- file.path(fake$paths$tables_folder, "county_plans", "trial")
  testthat::expect_setequal(list.files(trial_folder), paste0(
    c("county_gap", "county_growth", "county_rise", "still_listed",
      "placement", "loss_grid"), ".csv"
  ))
  all_text <- unlist(purrr::map(list.files(trial_folder, full.names = TRUE),
                                readLines))
  testthat::expect_false(any(stringr::str_detect(
    all_text, "\\b1\\d{9}\\b|80204|02139|25017"
  )))
  testthat::expect_error(run_step("full", 99), "already reported")
  known <- check_cut_off(
    load_patient_rows(fake$paths, fake$totals, FALSE),
    read_national_losses(national_path, 2013, 2023, FALSE), 2013, 2023, 5,
    57288, FALSE
  )$rise
  known_rise <- round(known$observed_rise[1], 1)
  testthat::expect_error(run_step("full", known_rise, c(1, 2)),
                         "already in the paper")
  finished <- run_step("full", known_rise, round(known$pct_of_rise[c(1, 4)],
                                                 1))
  # 70 outside plans become 52 and 44: 48 - 48 * 44 / 52 points
  testthat::expect_equal(finished$county_gap$gap_points, 48 * (1 - 44 / 52))
})

testthat::test_that("a county file for the wrong year stops the run", {
  testthat::expect_error(
    check_national_share(tibble::tibble(eligible = 100, enrolled = 52),
                         c(25, 33), 2013), "outside"
  )
})
