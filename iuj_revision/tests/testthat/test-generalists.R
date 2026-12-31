# Written before R/09_generalist_persistence.R. All rows are made up.
source_dir <- testthat::test_path("..", "..", "R")
purrr::walk(
  list.files(source_dir, pattern = "^0.*\\.R$", full.names = TRUE), source
)

toy_volume <- tibble::tribble(
  ~Rndrng_NPI, ~puf_year, ~specialty_group, ~annual_sling_count,
  "1", 2013L, "Urology", 20,         # kept: back in 2022
  "1", 2014L, "Urology", 40,
  "1", 2022L, "Urology", 15,
  "2", 2013L, "General OB/GYN", 12,  # not visible later
  "3", 2014L, "General OB/GYN", 16,  # visible in 2016 only: not visible later
  "3", 2016L, "General OB/GYN", 16,
  "4", 2013L, "URPS (OB/GYN)", 30,   # urogynecologist: outside the question
  "5", 2023L, "Urology", 18          # arrived later: outside the baseline
)

testthat::test_that("the kept and not-visible groups follow the definition", {
  outcome_rows <- define_persistence(toy_volume, 2013:2014, 2022:2023, FALSE)
  testthat::expect_equal(outcome_rows$Rndrng_NPI, c("1", "2", "3"))
  testthat::expect_equal(outcome_rows$kept_visible, c(TRUE, FALSE, FALSE))
  testthat::expect_equal(outcome_rows$baseline_volume, c(30, 12, 16))
})

testthat::test_that("overlapping windows are refused", {
  testthat::expect_error(
    define_persistence(toy_volume, 2013:2016, 2016:2018, FALSE), "after"
  )
})

testthat::test_that("rural means RUCA 4 or higher, and 99 is unknown", {
  testthat::expect_equal(
    classify_rural(c(1, 3, 4, 7.2, 10, 99, NA)),
    c(FALSE, FALSE, TRUE, TRUE, TRUE, NA, NA)
  )
})

testthat::test_that("Hall of Shame: old and new doctor-file headers both read", {
  archive_folder <- tempfile("archive")
  dir.create(file.path(archive_folder, "2014"), recursive = TRUE)
  readr::write_csv(tibble::tibble(
    NPI = c("1", "1", "2", "9"), `PAC ID` = 1:4, Gender = c("M", "M", "F", "M"),
    `Graduation year` = c(1980, 1980, 1999, 2000)
  ), file.path(archive_folder, "2014", "National_Downloadable_File.csv"))
  readr::write_csv(tibble::tibble(
    NPI = c("1", "3"), gndr = c("M", "F"), Grd_yr = c(1990, 2001)
  ), file.path(archive_folder, "DAC_NationalDownloadableFile.csv"))
  readr::write_csv(tibble::tibble(measure = 1),
                   file.path(archive_folder, "other_table.csv"))
  doctor_rows <- read_doctor_archives(archive_folder, c("1", "2", "3"), FALSE)
  testthat::expect_equal(doctor_rows$Rndrng_NPI, c("1", "2", "3"))
  # physician 1 has two graduation years ten years apart: treated as unknown
  testthat::expect_equal(doctor_rows$graduation_year, c(NA, 1999, 2001))
  testthat::expect_equal(doctor_rows$doctor_file_sex, c("M", "F", "F"))
})

testthat::test_that("small cells are hidden, and so is the one that reveals them", {
  counts <- tibble::tibble(
    characteristic = "Sex", level = c("Female", "Male", "Unknown"),
    n_kept = c(5, 60, 30), n_not_visible = c(40, 150, 20)
  )
  hidden <- hide_small_cells(counts, 11)
  testthat::expect_equal(hidden$n_kept, c("<11", "60", "hidden"))
  testthat::expect_equal(hidden$pct_kept, c("hidden", "28.6", "hidden"))
  testthat::expect_equal(hidden$n_not_visible, c("40", "150", "20"))
})

make_cohort <- function(n_surgeons, rural_multiplier, seed = 20261226) {
  set.seed(seed)
  tibble::tibble(
    Rndrng_NPI = as.character(seq_len(n_surgeons)),
    specialty_group = rep_len(c("Urology", "General OB/GYN"), n_surgeons),
    baseline_volume = 11 + stats::rpois(n_surgeons, 8),
    years_since_graduation = stats::runif(n_surgeons, 6, 40),
    sex = sample(c("Female", "Male"), n_surgeons, TRUE, c(0.3, 0.7)),
    is_rural = stats::runif(n_surgeons) < 0.3
  ) |>
    dplyr::mutate(kept_visible = stats::runif(n_surgeons) <
                    0.2 * ifelse(is_rural, rural_multiplier, 1))
}

testthat::test_that("a planted rural effect is found, and nothing is invented", {
  planted <- fit_persistence_models(make_cohort(4000, 2), 0.95, FALSE)
  rural_row <- dplyr::filter(planted, model == "Adjusted",
                             characteristic == "Rural practice")
  testthat::expect_equal(rural_row$risk_ratio, 2, tolerance = 0.2)
  testthat::expect_gt(rural_row$conf_low, 1)
  no_effect <- fit_persistence_models(make_cohort(4000, 1), 0.95, FALSE)
  null_row <- dplyr::filter(no_effect, model == "Adjusted",
                            characteristic == "Rural practice")
  testthat::expect_true(null_row$conf_low < 1 && null_row$conf_high > 1)
})

testthat::test_that("few events switch off the full model", {
  tiny <- fit_persistence_models(make_cohort(150, 1), 0.95, FALSE)
  testthat::expect_false("Adjusted" %in% tiny$model)
  testthat::expect_true("Volume and specialty only" %in% tiny$model)
})

testthat::test_that("uneven missing data is flagged", {
  uneven <- make_cohort(400, 1) |>
    dplyr::mutate(years_since_graduation = ifelse(
      !kept_visible & dplyr::row_number() %% 3 == 0, NA, years_since_graduation
    ))
  capture_rows <- summarise_capture(uneven, 10, FALSE)
  testthat::expect_true(dplyr::filter(
    capture_rows, characteristic == "Years since graduation"
  )$too_uneven)
  testthat::expect_false(dplyr::filter(
    capture_rows, characteristic == "Sex"
  )$too_uneven)
})

testthat::test_that("the precision table is monotone and fixed before the run", {
  precision <- expected_precision(400, c(0.15, 0.25), c(0.1, 0.3), 0.8, FALSE)
  testthat::expect_equal(nrow(precision), 4)
  small_group <- dplyr::filter(precision, exposed_share == 0.1)
  large_group <- dplyr::filter(precision, exposed_share == 0.3)
  testthat::expect_true(all(
    small_group$smallest_detectable_risk_ratio >
      large_group$smallest_detectable_risk_ratio
  ))
})

testthat::test_that("next-two-years rows use only years that can be judged", {
  follow_rows <- build_two_year_rows(toy_volume, 2023, FALSE)
  testthat::expect_true(all(follow_rows$puf_year <= 2021))
  first_urologist <- dplyr::filter(follow_rows, Rndrng_NPI == "1")
  testthat::expect_equal(first_urologist$seen_within_two_years, c(1, 0))
})

testthat::test_that("the whole analysis runs through the study's own code", {
  study_repo <- Sys.getenv("SLING_REPO")
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  set.seed(57288)
  input_folder <- tempfile("generalists")
  dir.create(file.path(input_folder, "doctor_files"), recursive = TRUE)
  path_in <- function(...) file.path(input_folder, ...)
  physicians <- tibble::tibble(
    Rndrng_NPI = as.character(1000000000 + 1:600),
    Rndrng_Prvdr_Type = rep(c("Urology", "Obstetrics & Gynecology"), 300),
    Rndrng_Prvdr_RUCA = rep(c(1, 1, 2, 5, 1, 9), 100),
    leave_year = sample(c(2014:2021, 2030), 600, TRUE,
                        c(rep(0.09, 8), 0.28))
  )
  tidyr::expand_grid(physicians, puf_year = 2013:2023) |>
    dplyr::filter(puf_year < leave_year) |>
    dplyr::mutate(
      Rndrng_Prvdr_Ent_Cd = "I", Rndrng_Prvdr_State_Abrvtn = "CO",
      HCPCS_Cd = "57288", Place_Of_Srvc = "F",
      Tot_Srvcs = 11 + stats::rpois(dplyr::n(), 7), Tot_Benes = Tot_Srvcs,
      Avg_Mdcr_Alowd_Amt = 640
    ) |>
    dplyr::select(-leave_year) |>
    saveRDS(path_in("cache.rds"))
  readr::write_csv(tibble::tibble(
    NPI = physicians$Rndrng_NPI, Gender = rep(c("M", "F", "M"), 200),
    `Graduation year` = rep(1970:1999, 20)
  ), path_in("doctor_files", "archive_2014.csv"))
  readr::write_csv(tibble::tibble(
    npi = as.character(1000000000 + seq(2, 600, 4)),
    subspecialty = "Female Pelvic Medicine and Reconstructive Surgery"
  ), path_in("abog.csv"))
  readr::write_csv(tibble::tibble(npi = "1000000001"), path_in("abu.csv"))
  generalist_inputs <- list(
    repo = study_repo, cache = path_in("cache.rds"), raw_folder = input_folder,
    abog = path_in("abog.csv"), abu = path_in("abu.csv"),
    certyear = path_in("none.csv"), work_folder = path_in("work"),
    tables_folder = path_in("tables"),
    doctor_archives = path_in("doctor_files")
  )
  checked <- run_generalist_analysis(generalist_inputs, "check", FALSE)
  testthat::expect_named(checked, c("capture", "precision"))
  full_tables <- run_generalist_analysis(generalist_inputs, "full", FALSE)
  testthat::expect_true("Adjusted" %in% full_tables$risk_ratios$model)
  trial_tables <- run_generalist_analysis(generalist_inputs, "trial", FALSE)
  testthat::expect_named(
    trial_tables, c("capture", "precision", "counts", "risk_ratios")
  )
  # leaving was random here, so no characteristic should stand out strongly
  adjusted <- dplyr::filter(full_tables$risk_ratios, model == "Adjusted")
  testthat::expect_true(all(adjusted$conf_low < 1.2 & adjusted$conf_high > 0.8))
  testthat::expect_equal(nrow(full_tables$two_year_risk_ratios), 5)
  written_files <- list.files(path_in("tables", "generalists"), "csv$")
  testthat::expect_length(written_files, 7)
  # no physician-level row leaves
  testthat::expect_true(all(purrr::map_int(full_tables, nrow) < 40))
})

testthat::test_that("Hall of Shame: survivor-only ages cannot be read", {
  # today's doctor file drops people who left, so age is known mostly for stayers
  risk_ratios <- tibble::tibble(
    model = c("One at a time", "One at a time", "Adjusted"),
    characteristic = c("Years since graduation, per 10", "Female",
                       "Rural practice")
  )
  capture_rows <- tibble::tibble(
    characteristic = c("Years since graduation", "Sex"),
    too_uneven = c(TRUE, FALSE)
  )
  testthat::expect_equal(
    mark_readable(risk_ratios, capture_rows)$can_be_read, c(FALSE, TRUE, FALSE)
  )
})

testthat::test_that("Hall of Shame: an unknown RUCA code never logs an NPI", {
  # on December 27 the warning named the physician's group, and so the NPI
  one_person <- tibble::tibble(
    Rndrng_NPI = "1000000002", specialty_group = "Urology",
    baseline_volume = 12, kept_visible = TRUE
  )
  testthat::expect_no_warning(described <- add_characteristics(
    one_person,
    tibble::tibble(Rndrng_NPI = "1000000002", puf_year = 2013,
                   Rndrng_Prvdr_RUCA = "Unknown"),
    tibble::tibble(Rndrng_NPI = "1000000002", graduation_year = 1990L,
                   doctor_file_sex = "F"), 2013, FALSE
  ))
  testthat::expect_true(is.na(described$is_rural))
})
