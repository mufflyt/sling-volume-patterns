# The three checks from files to tables, and on data where the truth is known.
# Every physician and name is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")

# ---- known truth ----
draw_listed <- function(n_people, mean_patients, first_id, specialty, year,
                        kept) {
  tibble::tibble(
    Rndrng_NPI = as.character(first_id + seq_len(n_people)),
    puf_year = year, Place_Of_Srvc = "F", specialty_group = specialty,
    n_patients = stats::rnbinom(n_people, size = 3, mu = mean_patients * kept)
  ) |>
    dplyr::mutate(n_services = .data$n_patients) |>
    dplyr::filter(.data$n_patients >= 11)
}
draw_two_years <- function(generalists_left) {
  set.seed(57288)
  dplyr::bind_rows(
    draw_listed(900, 22, 1e6, "URPS (OB/GYN)", 2013L, 1),
    draw_listed(900, 22, 1e6, "URPS (OB/GYN)", 2023L, 0.7),
    draw_listed(2500, 9, 2e6, "Urology", 2013L, 1),
    draw_listed(generalists_left, 9, 2e6, "Urology", 2023L, 0.7)
  )
}
truth_loss <- tibble::tibble(loss = "Known", kept = 0.7)

testthat::test_that("a rise made only by the cut-off is recognized", {
  checked <- check_cut_off(draw_two_years(2500), truth_loss, 2013, 2023, 60,
                           57288, FALSE)
  fitted_row <- dplyr::filter(checked$rise,
                              .data$approach == "Fitted distribution")
  testthat::expect_lt(fitted_row$pct_low, 100)
  testthat::expect_gt(fitted_row$pct_high, 100)
})

testthat::test_that("removing patients at random is close to the truth", {
  # the same surgeons in both years, each with a steady volume of their own
  set.seed(57288)
  steady_people <- tibble::tibble(
    person = 1:12000, is_certified = .data$person <= 3000,
    own_mean = stats::rgamma(12000, 3, scale = ifelse(.data$is_certified, 20,
                                                      8) / 3)
  )
  steady_rows <- purrr::map(c(`2013` = 1, `2023` = 0.7), function(kept) {
    dplyr::transmute(
      steady_people, Rndrng_NPI = as.character(.data$person),
      specialty_group = ifelse(.data$is_certified, "URPS (OB/GYN)",
                               "Urology"),
      Place_Of_Srvc = "F",
      n_patients = stats::rpois(12000, .data$own_mean * kept),
      n_services = .data$n_patients
    )
  }) |>
    dplyr::bind_rows(.id = "puf_year") |>
    dplyr::mutate(puf_year = as.integer(.data$puf_year)) |>
    dplyr::filter(.data$n_patients >= 11)
  checked <- check_cut_off(steady_rows, truth_loss, 2013, 2023, 2, 57288,
                           FALSE)
  testthat::expect_equal(checked$rise$pct_of_rise[1:2], c(100, 100),
                         tolerance = 0.12)
  # the raised cut-off overstates it, so it is only an upper limit
  testthat::expect_gt(checked$rise$pct_of_rise[3], 115)
})

testthat::test_that("a real departure is not blamed on the cut-off", {
  checked <- check_cut_off(draw_two_years(400), truth_loss, 2013, 2023, 60,
                           57288, FALSE)
  testthat::expect_true(all(checked$rise$pct_high[1:2] < 75))
  parts <- split_rise(draw_two_years(400), 2013, 2023, 60, 57288, FALSE)
  testthat::expect_equal(
    parts$surgeon_group[which.max(parts$points)], "General urologists"
  )
})

# ---- from files to tables ----
write_free_inputs <- function() {
  input_folder <- tempfile("free_checks")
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
  certified_obgyn <- dplyr::filter(people, .data$is_obgyn, .data$is_certified)
  readr::write_csv(tibble::tibble(
    npi = certified_obgyn$Rndrng_NPI,
    subspecialty = "Female Pelvic Medicine and Reconstructive Surgery"
  ), path_in("abog.csv"))
  readr::write_csv(tibble::tibble(
    npi = certified_obgyn$Rndrng_NPI,
    subspecialty = "Female Pelvic Medicine and Reconstructive Surgery",
    sub1startdate = rep_len(c("2013-06-01", "2018-06-01"), 60)
  ), path_in("abog_dated.csv"))
  readr::write_csv(tibble::tibble(npi = dplyr::filter(
    people, !.data$is_obgyn, .data$is_certified
  )$Rndrng_NPI), path_in("abu.csv"))
  list(
    paths = list(
      repo = study_repo, cache = path_in("puf_merged.rds"),
      abog = path_in("abog.csv"), abu = path_in("abu.csv"),
      work_folder = path_in("work"), tables_folder = path_in("tables")
    ),
    dated_roster = path_in("abog_dated.csv"),
    totals = c(dplyr::n_distinct(sling_rows$Rndrng_NPI),
               sum(sling_rows$Tot_Srvcs)),
    people = people, folder = input_folder
  )
}
national_path <- testthat::test_path("..", "..", "tables",
                                     "table_s1_ascertainment_by_year.csv")

testthat::test_that("trial writes every table, without a provider number", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_free_inputs()
  written <- run_free_checks(
    fake$paths, fake$dated_roster, "trial", national_path, NA_character_,
    fake$totals, 0, 20, 57288, FALSE
  )
  trial_folder <- file.path(fake$paths$tables_folder, "free_checks", "trial")
  testthat::expect_setequal(
    list.files(trial_folder), paste0(names(written), ".csv")
  )
  all_text <- unlist(purrr::map(
    list.files(trial_folder, full.names = TRUE), readLines
  ))
  testthat::expect_false(any(stringr::str_detect(all_text, "\\b1\\d{9}\\b")))
  # three versions, and each one adds up the same way in all three tables
  sums_of <- function(table_name) {
    dplyr::summarise(written[[table_name]], total = sum(.data$points),
                     .by = "version")$total
  }
  testthat::expect_length(sums_of("rise_sources"), 3)
  testthat::expect_equal(sums_of("rise_sources"),
                         sums_of("rise_sources_by_part"))
  testthat::expect_equal(sums_of("rise_sources"),
                         sums_of("rise_sources_by_group"))
})

testthat::test_that("Hall of Shame: other totals or another rise stop it", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_free_inputs()
  testthat::expect_error(run_free_checks(
    fake$paths, character(), "trial", national_path, NA_character_,
    c(1507, 139296), 16.4, 20, 57288, FALSE
  ), "already reported")
  testthat::expect_error(run_free_checks(
    fake$paths, character(), "full", national_path, NA_character_,
    fake$totals, 99, 5, 57288, FALSE
  ), "not the 99")
  testthat::expect_false(dir.exists(fake$paths$tables_folder))
})

write_fake_nppes <- function(people, folder) {
  nppes_path <- file.path(folder, "npidata_pfile_made_up.csv")
  taxonomy_columns <- stats::setNames(
    as.list(c("207V00000X", rep(NA_character_, 14))),
    paste0("Healthcare Provider Taxonomy Code_", 1:15)
  )
  tibble::tibble(
    NPI = people$Rndrng_NPI, `Entity Type Code` = "1",
    `Provider Organization Name (Legal Business Name)` = NA_character_,
    `Provider Last Name (Legal Name)` = paste0("LAST", people$position),
    `Provider First Name` = "TEST",
    `Provider Business Practice Location Address City Name` = "TESTVILLE",
    `Provider Business Practice Location Address State Name` = "CO",
    !!!taxonomy_columns
  ) |>
    readr::write_csv(nppes_path, na = "")
  nppes_path
}

testthat::test_that("the sample can be drawn, filled in and scored", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_free_inputs()
  run_step <- function(step) {
    run_free_checks(
      fake$paths, character(), step, national_path,
      write_fake_nppes(fake$people, fake$folder), fake$totals, 0, 100, 57288,
      FALSE
    )
  }
  run_step("sample")
  sheet_folder <- file.path(fake$paths$work_folder, "hand_check")
  testthat::expect_setequal(list.files(sheet_folder), c(
    "reviewer_1.csv", "reviewer_2.csv", "answer_key.csv"
  ))
  # nothing with names reaches the tables folder
  testthat::expect_false(dir.exists(fake$paths$tables_folder))
  # a second draw must not wipe sheets that are being filled in
  testthat::expect_error(run_step("sample"), "Already there")
  # blank sheets can't be scored
  testthat::expect_error(run_step("score"), "yes, no or unclear")
  answer_key <- readr::read_csv(file.path(sheet_folder, "answer_key.csv"),
                                show_col_types = FALSE)
  purrr::walk(c("reviewer_1.csv", "reviewer_2.csv"), function(file_name) {
    sheet_path <- file.path(sheet_folder, file_name)
    readr::read_csv(sheet_path, show_col_types = FALSE) |>
      dplyr::left_join(dplyr::select(answer_key, "record_id", "surgeon_group"),
                       by = "record_id") |>
      dplyr::mutate(ever_certified = ifelse(stringr::str_detect(
        .data$surgeon_group, "^Urogyn"
      ), "Yes ", "no")) |>
      dplyr::select(-"surgeon_group") |>
      readr::write_csv(sheet_path, na = "")
  })
  scored <- run_step("score")
  testthat::expect_equal(scored$hand_check_agreement$pct_agreement, 100)
  testthat::expect_true(file.exists(file.path(
    fake$paths$tables_folder, "free_checks", "hand_check_error_rates.csv"
  )))
})
