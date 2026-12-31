# The certification timing check from files to tables. Everyone is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")
totals_file <- testthat::test_path("..", "..", "inputs",
                                   "urology_certificates_by_year.csv")

write_timing_inputs <- function() {
  input_folder <- tempfile("timing_run")
  dir.create(input_folder)
  path_in <- function(file_name) file.path(input_folder, file_name)
  set.seed(57288)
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
      Avg_Mdcr_Alowd_Amt = 640, Rndrng_Prvdr_RUCA = 1, .data$puf_year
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
  # 57 of the 60 certified OB/GYNs have a date, a third of them after 2016
  dated <- certified$Rndrng_NPI[certified$is_obgyn][1:57]
  readr::write_csv(tibble::tibble(
    npi = dated,
    subspecialty = "Female Pelvic Medicine and Reconstructive Surgery",
    sub1startdate = rep(c("2013-06-01", "2014-06-01", "2018-06-01"), 19)
  ), path_in("dated.csv"))
  list(
    paths = list(
      repo = study_repo, cache = path_in("puf_merged.rds"),
      abog = path_in("abog.csv"), abu = path_in("abu.csv"),
      work_folder = input_folder, tables_folder = path_in("tables")
    ),
    roster = path_in("dated.csv"),
    totals = c(dplyr::n_distinct(sling_rows$Rndrng_NPI),
               sum(sling_rows$Tot_Srvcs))
  )
}

testthat::test_that("the check runs from files to tables", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  made <- write_timing_inputs()
  run_it <- function(step, rise = 16.4) {
    suppressMessages(run_certification_timing(
      made$paths, made$roster, NA_character_, step, totals_file, made$totals,
      rise, c(2, 1.5, 2.7), n_resamples = 30, seed = 57288, verbose = TRUE
    ))
  }
  trial <- run_it("trial")
  testthat::expect_equal(nrow(trial$yearly_share), 7 * 11)
  testthat::expect_equal(nrow(trial$change), 7 * 3)
  testthat::expect_equal(
    round(trial$years_known$pct_known[trial$years_known$board == "OB/GYN"]),
    95
  )
  testthat::expect_equal(
    trial$years_known$pct_known[trial$years_known$board == "Urology"], 0
  )
  first_full_year <- dplyr::filter(
    trial$yearly_share, .data$rule == timing_rules[["next_year"]],
    .data$year == 2013
  )
  testthat::expect_equal(first_full_year$pct_urogynecologist, rep(0, 3))
  written <- list.files(file.path(made$paths$tables_folder,
                                  "certification_timing", "trial"),
                        full.names = TRUE)
  testthat::expect_length(written, 7)
  written_text <- unlist(purrr::map(written, readLines))
  testthat::expect_false(any(stringr::str_detect(written_text,
                                                 "\\b1\\d{9}\\b")))
  # made-up data can't give the paper's numbers, so "full" must stop
  testthat::expect_error(run_it("full"), "already reported")
})
