# The Medicare Advantage check from files to tables. Every physician is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")
national_path <- testthat::test_path("..", "..", "tables",
                                     "table_s1_ascertainment_by_year.csv")

write_unequal_inputs <- function() {
  input_folder <- tempfile("unequal_loss")
  dir.create(input_folder)
  path_in <- function(file_name) file.path(input_folder, file_name)
  set.seed(57288)
  # odd numbers OB/GYN, even urology; the first 60 of each are certified
  people <- tibble::tibble(
    position = 1:240, Rndrng_NPI = as.character(1000000000 + position),
    is_obgyn = position %% 2 == 1, is_certified = position <= 120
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
  list(
    paths = list(
      repo = study_repo, cache = path_in("puf_merged.rds"),
      abog = path_in("abog.csv"), abu = path_in("abu.csv"),
      work_folder = path_in("work"), tables_folder = path_in("tables")
    ),
    totals = c(dplyr::n_distinct(sling_rows$Rndrng_NPI),
               sum(sling_rows$Tot_Srvcs))
  )
}

testthat::test_that("trial writes four tables, without a provider number", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_unequal_inputs()
  run_unequal_loss(fake$paths, "trial", national_path, fake$totals, 0, c(0, 0),
                   5, 57288, FALSE)
  trial_folder <- file.path(fake$paths$tables_folder, "unequal_loss", "trial")
  testthat::expect_setequal(list.files(trial_folder), paste0(
    c("rise", "needed_loss", "group_changes", "reading"), ".csv"
  ))
  all_text <- unlist(purrr::map(
    list.files(trial_folder, full.names = TRUE), readLines
  ))
  testthat::expect_false(any(stringr::str_detect(all_text, "\\b1\\d{9}\\b")))
})

testthat::test_that("full runs only when the paper's numbers come back", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_unequal_inputs()
  patient_rows <- load_patient_rows(fake$paths, fake$totals, FALSE)
  earlier <- check_cut_off(
    patient_rows, read_national_losses(national_path, 2013, 2023, FALSE), 2013,
    2023, 5, 57288, FALSE
  )$rise
  known_rise <- round(earlier$observed_rise[1], 1)
  known_pct <- round(earlier$pct_of_rise[c(1, 4)], 1)
  run_full <- function(totals, rise, pct) {
    run_unequal_loss(fake$paths, "full", national_path, totals, rise, pct, 5,
                     57288, FALSE)
  }
  testthat::expect_error(run_full(c(1507, 139296), known_rise, known_pct),
                         "already reported")
  testthat::expect_error(run_full(fake$totals, 99, known_pct),
                         "already reported")
  testthat::expect_error(run_full(fake$totals, known_rise, c(1, 2)),
                         "already in the paper")
  testthat::expect_false(dir.exists(fake$paths$tables_folder))
  finished <- run_full(fake$totals, known_rise, known_pct)
  testthat::expect_equal(nrow(finished$rise), 18)
  testthat::expect_equal(nrow(finished$needed_loss), 6)
  testthat::expect_equal(nrow(finished$group_changes), 4)
})
