# Written before R/16_urogynecologist_tracing.R. All physicians are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")
urps_name <- "Female Pelvic Medicine & Reconstructive Surgery"

toy_volume <- tibble::tribble(
  ~Rndrng_NPI, ~puf_year, ~specialty_group, ~annual_sling_count,
  "1001", 2013L, "URPS (OB/GYN)", 20, "1001", 2023L, "URPS (OB/GYN)", 25,
  "1002", 2014L, "URPS (urology)", 12,
  "1003", 2013L, "General OB/GYN", 14,
  "1004", 2013L, "Urology", 30, "1004", 2022L, "URPS (urology)", 30,
  "1005", 2013L, "MIGS", 30,
  "1006", 2013L, "Urology", 11, "1006", 2014L, "URPS (urology)", 13,
  "1007", 2016L, "URPS (OB/GYN)", 40
)

testthat::test_that("everyone is placed once, in the baseline group", {
  traced <- define_traced_groups(toy_volume, 2013:2014, 2022:2023, FALSE)
  testthat::expect_equal(traced$Rndrng_NPI,
                         c("1001", "1002", "1003", "1004", "1006"))
  testthat::expect_equal(traced$is_urogynecologist,
                         c(TRUE, TRUE, FALSE, FALSE, FALSE))
  testthat::expect_equal(traced$kept_visible, c(TRUE, FALSE, FALSE, TRUE,
                                                FALSE))
  testthat::expect_equal(traced$training,
                         c("OB/GYN", "Urology", "OB/GYN", "Urology", "Urology"))
  # 1006 was in both groups and stays with the generalists, as reported
  testthat::expect_equal(traced$baseline_volume[5], 11)
  # 1004 and 1006 were classed as urogynecologists after that
  testthat::expect_equal(traced$changed_group,
                         c(FALSE, FALSE, FALSE, TRUE, TRUE))
})

testthat::test_that("the generalists are the ones already reported", {
  traced <- define_traced_groups(toy_volume, 2013:2014, 2022:2023, FALSE)
  testthat::expect_equal(
    dplyr::filter(traced, !is_urogynecologist)$Rndrng_NPI,
    define_persistence(toy_volume, 2013:2014, 2022:2023, FALSE)$Rndrng_NPI
  )
  status_rows <- dplyr::mutate(traced, practice_status = factor(
    status_levels[c(1, 2, 2, 1, 2)], levels = status_levels
  ))
  testthat::expect_silent(
    check_known_generalists(status_rows, c(1, 2, 0, 0), FALSE)
  )
  testthat::expect_error(
    check_known_generalists(status_rows, c(78, 232, 31, 57), FALSE),
    "already reported"
  )
})

testthat::test_that("Hall of Shame: certified later is not certified by 2014", {
  write_roster <- function(start_dates) {
    roster_path <- tempfile(fileext = ".csv")
    readr::write_csv(tibble::tibble(
      npi = c("1001", "1010", "1011"), subspecialty = urps_name,
      sub1startdate = start_dates
    ), roster_path)
    roster_path
  }
  traced <- tibble::tibble(
    Rndrng_NPI = c("1001", "1010", "1011", "1012", "1003"),
    is_urogynecologist = c(TRUE, TRUE, TRUE, TRUE, FALSE), training = "OB/GYN"
  )
  dated <- add_certification_timing(
    traced, c(write_roster(c("2013-06-01", "2018-06-01", NA)),
              testthat::test_path("fixtures",
                                  "roster_without_dates_hall_of_shame.csv")),
    2014, 90, FALSE
  )
  testthat::expect_equal(dated$traced_rows$certified_by_baseline,
                         c(TRUE, FALSE, NA, NA, NA))
  testthat::expect_equal(dated$date_check$pct_dated, 50)
  testthat::expect_false(dated$date_check$can_be_read)
  # no roster with dates is an answer, not a crash
  undated <- add_certification_timing(traced, character(), 2014, 90, FALSE)
  testthat::expect_equal(undated$date_check$pct_dated, 0)
  testthat::expect_true(all(is.na(undated$traced_rows$certified_by_baseline)))
})

make_people <- function(n_each = 1500, true_ratio = 1) {
  # volume alone decides who stays, times the true ratio for urogynecologists
  set.seed(57288)
  tibble::tibble(
    Rndrng_NPI = as.character(seq_len(2 * n_each)),
    is_urogynecologist = rep(c(TRUE, FALSE), each = n_each),
    training = rep(c("OB/GYN", "Urology"), n_each),
    baseline_volume = 11 + stats::rnbinom(
      2 * n_each, mu = ifelse(is_urogynecologist, 14, 5), size = 2
    ),
    years_since_graduation = stats::runif(2 * n_each, 5, 40),
    sex = sample(c("Female", "Male"), 2 * n_each, TRUE),
    certified_by_baseline = ifelse(is_urogynecologist & training == "OB/GYN",
                                   TRUE, NA),
    kept_visible = stats::runif(2 * n_each) < pmin(
      0.95, 0.012 * baseline_volume * ifelse(is_urogynecologist, true_ratio, 1)
    ),
    practice_status = factor(ifelse(
      kept_visible, status_levels[1],
      sample(status_levels[2:4], 2 * n_each, TRUE, c(0.6, 0.15, 0.25))
    ), levels = status_levels)
  )
}

testthat::test_that("volume explains a gap that volume made", {
  ratios <- fit_group_ratios(make_people(), 0.95, FALSE) |>
    dplyr::filter(comparison == "Everyone", outcome == "Slings visible again")
  unadjusted <- dplyr::filter(ratios, model == "Not adjusted")
  by_volume <- dplyr::filter(ratios, model == "Baseline volume")
  testthat::expect_gt(unadjusted$conf_low, 1.2)
  testthat::expect_lt(by_volume$conf_low, 1)
  testthat::expect_gt(by_volume$conf_high, 1)
})

testthat::test_that("a true difference is recovered after adjustment", {
  ratios <- fit_group_ratios(make_people(3000, 1.6), 0.95, FALSE)
  by_volume <- dplyr::filter(ratios, comparison == "Everyone",
                             outcome == "Slings visible again",
                             model == "Baseline volume")
  testthat::expect_lt(abs(by_volume$risk_ratio - 1.6), 0.2)
  testthat::expect_setequal(unique(ratios$comparison), c(
    "Everyone", "Trained in OB/GYN", "Trained in urology",
    "Certified by 2014, trained in OB/GYN"
  ))
})

testthat::test_that("too few outcomes means no model", {
  ratios <- fit_group_ratios(make_people(30), 0.95, FALSE)
  small <- dplyr::filter(ratios, comparison == "Trained in urology",
                         model == "Volume, graduation and sex")
  testthat::expect_true(all(is.na(small$risk_ratio)))
  testthat::expect_true(all(small$note == "Too few outcomes"))
})

testthat::test_that("bands add up and small counts are hidden", {
  bands <- count_volume_bands(make_people(200))
  testthat::expect_equal(unique(bands$volume_band),
                         c("11 to 14", "15 to 19", "20 to 29", "30 or more"))
  shown <- suppressWarnings(as.numeric(c(bands$n_visible,
                                         bands$n_not_visible)))
  testthat::expect_true(all(is.na(shown) | shown == 0 | shown >= 11))
  few <- count_volume_bands(make_people(20))
  testthat::expect_true(any(few$pct_visible == "hidden"))
})

testthat::test_that("the reading follows the rules fixed in advance", {
  make_ratio <- function(low, certified_low) {
    tibble::tibble(
      comparison = c("Everyone", "Certified by 2014, trained in OB/GYN"),
      outcome = "Slings visible again", model = "Baseline volume",
      conf_low = c(low, certified_low)
    )
  }
  testthat::expect_match(read_tracing(make_ratio(1.2, 1.1), TRUE)$reading,
                         "larger than expected")
  testthat::expect_match(read_tracing(make_ratio(0.9, 1.1), TRUE)$reading,
                         "Starting volume may explain")
  testthat::expect_match(read_tracing(make_ratio(1.2, 0.9), TRUE)$reading,
                         "Later certification may explain part")
  testthat::expect_match(read_tracing(make_ratio(1.2, 1.1), FALSE)$reading,
                         "Later certification may explain part")
  testthat::expect_match(read_tracing(make_ratio(1.2, NA), TRUE)$reading,
                         "Later certification may explain part")
})

testthat::test_that("the whole tracing runs on the study's own code", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  set.seed(57288)
  input_folder <- tempfile("tracing")
  dir.create(file.path(input_folder, "doctor_files"), recursive = TRUE)
  path_in <- function(...) file.path(input_folder, ...)
  physicians <- tibble::tibble(
    npi = as.character(1000000000 + 1:800),
    is_urps = as.numeric(npi) %% 4 == 1,
    last_sling = ifelse(stats::runif(800) < ifelse(is_urps, 0.6, 0.2), 2023,
                        sample(2014:2021, 800, TRUE)),
    practice = ifelse(last_sling == 2023, "bills",
                      sample(c("bills", "prescribes", "left"), 800, TRUE,
                             c(0.6, 0.15, 0.25)))
  )
  person_years <- tidyr::expand_grid(physicians, year = 2013:2023)
  person_years |>
    dplyr::filter(year <= last_sling) |>
    dplyr::transmute(
      Rndrng_NPI = npi, puf_year = year, Rndrng_Prvdr_Ent_Cd = "I",
      Rndrng_Prvdr_Type = ifelse(as.numeric(npi) %% 2 == 0, "Urology",
                                 "Obstetrics & Gynecology"),
      Rndrng_Prvdr_RUCA = 1, Rndrng_Prvdr_State_Abrvtn = "CO",
      HCPCS_Cd = "57288", Place_Of_Srvc = "F",
      Tot_Srvcs = 11 + stats::rpois(dplyr::n(), 7), Tot_Benes = Tot_Srvcs,
      Avg_Mdcr_Alowd_Amt = 640
    ) |>
    saveRDS(path_in("cache.rds"))
  readr::write_csv(tibble::tibble(
    NPI = physicians$npi, gndr = sample(c("M", "F"), 800, TRUE),
    Grd_yr = rep(1970:1989, 40)
  ), path_in("doctor_files", "archive_2014.csv"))
  urps_ids <- physicians$npi[physicians$is_urps]
  readr::write_csv(tibble::tibble(npi = urps_ids, subspecialty = urps_name),
                   path_in("abog.csv"))
  readr::write_csv(tibble::tibble(
    npi = urps_ids, subspecialty = urps_name,
    sub1startdate = rep_len(c("2013-06-01", "2013-06-01", "2018-06-01"),
                            length(urps_ids))
  ), path_in("dated.csv"))
  readr::write_csv(tibble::tibble(npi = "1999999998"), path_in("abu.csv"))
  connection <- DBI::dbConnect(RSQLite::SQLite(), path_in("medicare.sqlite"))
  purrr::walk(2013:2023, function(data_year) {
    this_year <- dplyr::filter(person_years, year == data_year)
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_", data_year),
      dplyr::filter(this_year, year <= last_sling | practice == "bills") |>
        dplyr::transmute(
          Rndrng_NPI = npi, Tot_Benes = 150,
          Rndrng_Prvdr_Type = ifelse(as.numeric(npi) %% 2 == 0, "Urology",
                                     "Obstetrics & Gynecology")
        )
    )
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_by_service_", data_year),
      dplyr::filter(this_year, practice == "bills") |>
        dplyr::transmute(Rndrng_NPI = npi, HCPCS_Cd = "52000", Tot_Srvcs = 20)
    )
    DBI::dbWriteTable(
      connection, sprintf("MUP_DPR_RY25_P04_V10_DY%d_NPI", data_year - 2000),
      dplyr::filter(this_year, year <= last_sling | practice != "left") |>
        dplyr::transmute(PRSCRBR_NPI = npi, Tot_Clms = 40)
    )
  })
  DBI::dbDisconnect(connection)
  tracing_inputs <- list(
    repo = study_repo, cache = path_in("cache.rds"), raw_folder = input_folder,
    abog = path_in("abog.csv"), abu = path_in("abu.csv"),
    certyear = path_in("none.csv"), work_folder = path_in("work"),
    tables_folder = path_in("tables"),
    doctor_archives = path_in("doctor_files"),
    medicare_database = path_in("medicare.sqlite")
  )
  testthat::expect_named(
    run_tracing_analysis(tracing_inputs, path_in("dated.csv"), "check", NULL,
                         verbose = FALSE),
    c("coverage", "date_check", "groups")
  )
  testthat::expect_type(
    run_tracing_analysis(tracing_inputs, path_in("dated.csv"), "trial", NULL,
                         verbose = FALSE), "list"
  )
  known_status <- physicians |>
    dplyr::filter(!is_urps) |>
    dplyr::summarise(
      sum(last_sling == 2023), sum(last_sling < 2023 & practice == "bills"),
      sum(practice == "prescribes"), sum(practice == "left")
    ) |>
    unlist(use.names = FALSE)
  tables <- run_tracing_analysis(tracing_inputs, path_in("dated.csv"), "full",
                                 known_status,
                         verbose = FALSE)
  traced_status <- dplyr::filter(tables$practice_status,
                                 years_checked == "2022 to 2023")
  testthat::expect_equal(
    traced_status$n[traced_status$physician_group == "Urogynecologists" &
                      traced_status$practice_status == status_levels[1]],
    as.character(sum(physicians$is_urps & physicians$last_sling == 2023))
  )
  testthat::expect_equal(tables$date_check$pct_dated, 100)
  main_ratio <- dplyr::filter(
    tables$risk_ratios, comparison == "Everyone",
    outcome == "Slings visible again", model == "Baseline volume"
  )
  testthat::expect_gt(main_ratio$conf_low, 1.5)
  if (Sys.getenv("SHOW_TABLES") != "") {
    purrr::walk(tables, ~ print(as.data.frame(.x)))
  }
  # everyone is counted once by starting years
  testthat::expect_equal(
    sum(as.numeric(tables$starting_years_counts$n_physicians)), 800
  )
  written <- list.files(path_in("tables", "tracing"), "csv$",
                        full.names = TRUE)
  testthat::expect_equal(length(written), length(tables))
  testthat::expect_false(any(stringr::str_detect(
    unlist(purrr::map(written, readr::read_lines)), "\\b1\\d{9}\\b"
  )))
  testthat::expect_error(
    run_tracing_analysis(tracing_inputs, path_in("dated.csv"), "full",
                         known_status + 1,
                         verbose = FALSE), "already reported"
  )
  # the four groups, asked for by giving their known counts
  group_rows <- dplyr::filter(physicians, last_sling == 2023)
  group_counts <- c(sum(group_rows$is_urps), 0,
                    sum(as.numeric(group_rows$npi) %% 2 == 0),
                    sum(!group_rows$is_urps &
                          as.numeric(group_rows$npi) %% 2 == 1))
  split_tables <- run_tracing_analysis(
    tracing_inputs, path_in("dated.csv"), "full", known_status,
    tables_subfolder = "four_groups", verbose = FALSE,
    known_group_counts = group_counts
  )
  testthat::expect_true(all(c(
    "four_groups_counts", "four_groups_ratios", "four_groups_last_counts",
    "four_groups_generalist_ratios", "four_groups_work",
    "four_groups_active"
  ) %in% names(split_tables)))
  testthat::expect_equal(
    split_tables$four_groups_active$n_with_slings,
    as.character(sum(physicians$is_urps & physicians$last_sling == 2023))
  )
  testthat::expect_length(
    list.files(path_in("tables", "four_groups"), "csv$"), length(split_tables)
  )
  testthat::expect_error(run_tracing_analysis(
    tracing_inputs, path_in("dated.csv"), "full", known_status,
    verbose = FALSE, known_group_counts = group_counts + 1
  ), "already reported")
})
