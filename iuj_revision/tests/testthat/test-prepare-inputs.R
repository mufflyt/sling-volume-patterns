# Written before R/11_prepare_inputs.R. All rows are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)

toy_roster <- tibble::tibble(
  npi = c("1000000001", "1000000002", "1000000003", "NA"),
  name = c("A", "B", "C", "D"), city = "Denver", state = "CO",
  status = c("net-new (in model)",
             "dual-boarded, held out (general-urology taxonomy)",
             "not in model", "unmatched to NPI")
)

testthat::test_that("the urology roster drops retired and unmatched rows only", {
  roster_path <- tempfile(fileext = ".csv")
  readr::write_csv(toy_roster, roster_path)
  roster_rows <- build_urology_roster(roster_path, 2, FALSE)
  testthat::expect_equal(roster_rows$npi, c("1000000001", "1000000002"))
  testthat::expect_named(roster_rows,
                         c("npi", "abu_name", "city", "state", "source"))
  testthat::expect_error(build_urology_roster(roster_path, 355, FALSE), "355")
})

make_service_database <- function(service_rows, years) {
  connection <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  purrr::walk(years, function(year) {
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_by_service_", year),
      dplyr::select(dplyr::filter(service_rows, .data$puf_year == .env$year),
                    -"puf_year")
    )
  })
  connection
}
toy_service <- tidyr::expand_grid(
  Rndrng_NPI = 1000000001, puf_year = 2013:2014,
  HCPCS_Cd = c("57288", "99213")
) |>
  dplyr::mutate(
    Rndrng_Prvdr_Ent_Cd = "I", Rndrng_Prvdr_Type = "Urology",
    Rndrng_Prvdr_State_Abrvtn = "CO", Rndrng_Prvdr_RUCA = "1",
    Place_Of_Srvc = "F", Tot_Benes = "12", Tot_Srvcs = "13",
    Avg_Mdcr_Alowd_Amt = "640.5"
  )

testthat::test_that("sling rows come out of the service tables as numbers", {
  connection <- make_service_database(
    dplyr::bind_rows(toy_service, toy_service), 2013:2014 # imported twice
  )
  on.exit(DBI::dbDisconnect(connection))
  sling_rows <- extract_sling_rows(connection, 2013:2014, "57288", FALSE)
  testthat::expect_equal(nrow(sling_rows), 2)
  testthat::expect_equal(sling_rows$Rndrng_NPI, rep("1000000001", 2))
  testthat::expect_equal(sling_rows$Tot_Srvcs, c(13, 13))
  testthat::expect_equal(sling_rows$puf_year, 2013:2014)
})

testthat::test_that("a service table without a needed column stops the run", {
  connection <- make_service_database(
    dplyr::select(toy_service, -"Avg_Mdcr_Alowd_Amt"), 2013:2014
  )
  on.exit(DBI::dbDisconnect(connection))
  testthat::expect_error(
    extract_sling_rows(connection, 2013:2014, "57288", FALSE),
    "Avg_Mdcr_Alowd_Amt"
  )
})

testthat::test_that("whole tables are counted for the other procedures", {
  connection <- make_service_database(toy_service, 2013:2014)
  on.exit(DBI::dbDisconnect(connection))
  table_check <- count_table_rows(
    connection, 2013:2014,
    tibble::tibble(year = 2013:2014, cms_table_rows = c(2, NA)), FALSE
  )
  testthat::expect_equal(table_check$table_rows_found, c(2, 2))
  testthat::expect_equal(table_check$pct_of_medicare, c(100, NA))
})

toy_published <- tidyr::expand_grid(
  year = 2013:2014, specialty = c("Urology", "General OB/GYN", "MIGS")
) |>
  dplyr::mutate(n_services = 1000, n_surgeons = c(100, 100, 3, 100, 100, 3))

testthat::test_that("Hall of Shame: right totals with the wrong split fail", {
  # a wrong roster moves surgeons between groups and leaves the total alone
  swapped <- dplyr::mutate(toy_published, n_surgeons = dplyr::case_when(
    specialty == "Urology" ~ 120, specialty == "General OB/GYN" ~ 80,
    TRUE ~ n_surgeons
  ))
  testthat::expect_true(measure_reproduction(toy_published, toy_published,
                                             "a", 2, 3, FALSE)$passed)
  swapped_check <- measure_reproduction(swapped, toy_published, "b", 2, 3,
                                        FALSE)
  testthat::expect_false(swapped_check$passed)
  testthat::expect_equal(swapped_check$worst_total_gap_pct, 0)
  # three MIGS surgeons cannot fail the check by themselves
  one_migs <- dplyr::mutate(toy_published, n_surgeons = ifelse(
    specialty == "MIGS", 4, n_surgeons
  ))
  testthat::expect_true(measure_reproduction(one_migs, toy_published, "c", 2,
                                             3, FALSE)$passed)
})

testthat::test_that("inputs are rebuilt and checked with the study's code", {
  study_repo <- Sys.getenv("SLING_REPO")
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  set.seed(57288)
  input_folder <- tempfile("prepare")
  dir.create(input_folder)
  path_in <- function(...) file.path(input_folder, ...)
  physicians <- tibble::tibble(
    Rndrng_NPI = as.character(1000000000 + 1:400),
    Rndrng_Prvdr_Type = rep(c("Urology", "Obstetrics & Gynecology"), 200)
  )
  service_rows <- tidyr::expand_grid(physicians, puf_year = 2013:2024,
                                     HCPCS_Cd = c("57288", "99213")) |>
    dplyr::mutate(
      Rndrng_Prvdr_Ent_Cd = "I", Rndrng_Prvdr_State_Abrvtn = "CO",
      Rndrng_Prvdr_RUCA = 1, Place_Of_Srvc = "F",
      Tot_Srvcs = 11 + stats::rpois(dplyr::n(), 6), Tot_Benes = Tot_Srvcs,
      Avg_Mdcr_Alowd_Amt = 640
    )
  database <- DBI::dbConnect(RSQLite::SQLite(), path_in("medicare.sqlite"))
  purrr::walk(2013:2024, function(year) {
    DBI::dbWriteTable(database, paste0("medicare_part_b_by_service_", year),
                      dplyr::select(dplyr::filter(
                        service_rows, puf_year == .env$year
                      ), -"puf_year"))
  })
  DBI::dbDisconnect(database)
  readr::write_csv(tibble::tibble(
    npi = as.character(1000000000 + seq(1, 80, 2)), name = "x", city = "x",
    state = "CO", status = "net-new (in model)"
  ), path_in("urology.csv"))
  write_abog <- function(npi_numbers, file_name) {
    readr::write_csv(tibble::tibble(
      npi = as.character(1000000000 + npi_numbers),
      subspecialty = "Female Pelvic Medicine and Reconstructive Surgery",
      sub1startdate = "2014-01-01"
    ), path_in(file_name))
  }
  write_abog(seq(2, 200, 2), "abog_right.csv")
  write_abog(seq(2, 40, 2), "abog_wrong.csv")
  published <- tidyr::expand_grid(year = 2013:2023, tibble::tibble(
    specialty = c("URPS (OB/GYN)", "URPS (urology)", "Urology",
                  "General OB/GYN"),
    n_surgeons = c(100, 40, 160, 100)
  )) |>
    dplyr::left_join(
      service_rows |>
        dplyr::filter(HCPCS_Cd == "57288") |>
        dplyr::mutate(number = as.numeric(Rndrng_NPI) - 1e9,
                      specialty = dplyr::case_when(
                        number %% 2 == 0 & number <= 200 ~ "URPS (OB/GYN)",
                        number %% 2 == 0 ~ "General OB/GYN",
                        number < 80 ~ "URPS (urology)", TRUE ~ "Urology"
                      )) |>
        dplyr::summarise(n_services = sum(Tot_Srvcs),
                         .by = c("puf_year", "specialty")),
      by = c("year" = "puf_year", "specialty")
    )
  medicare_counts <- service_rows |>
    dplyr::filter(HCPCS_Cd == "57288") |>
    dplyr::count(year = puf_year, name = "cms_sling_rows")
  # the published 2018 to 2023 table came from files that stopped at NPI 320
  short_published <- service_rows |>
    dplyr::filter(HCPCS_Cd == "57288", puf_year <= 2023) |>
    dplyr::mutate(number = as.numeric(Rndrng_NPI) - 1e9) |>
    dplyr::filter(puf_year <= 2017 | number <= 320) |>
    dplyr::mutate(specialty = dplyr::case_when(
      number %% 2 == 0 & number <= 200 ~ "URPS (OB/GYN)",
      number %% 2 == 0 ~ "General OB/GYN",
      number < 80 ~ "URPS (urology)", TRUE ~ "Urology"
    )) |>
    dplyr::summarise(n_services = sum(Tot_Srvcs), n_surgeons = dplyr::n(),
                     .by = c("puf_year", "specialty")) |>
    dplyr::rename(year = "puf_year")
  prepared <- prepare_study_inputs(
    study_repo = study_repo, medicare_database = path_in("medicare.sqlite"),
    urology_roster = path_in("urology.csv"),
    abog_candidates = path_in(c("abog_wrong.csv", "abog_right.csv")),
    work_folder = path_in("work"), published_volume = short_published,
    cms_counts = medicare_counts, cut_off_years = 2018:2023,
    tables_folder = path_in("checks"), expected_urology_npis = 40, verbose = FALSE
  )
  testthat::expect_equal(prepared$candidate[prepared$chosen],
                         "abog_right.csv")
  testthat::expect_setequal(
    list.files(path_in("work")),
    c("puf_merged.rds", "puf_2024_57288.rds", "abu_urps_npi.csv",
      "abog_npi.csv")
  )
  cut_offs <- readr::read_csv(path_in("checks", "published_file_cut_offs.csv"),
                              show_col_types = FALSE)
  testthat::expect_equal(cut_offs$surgeons_kept, rep(320, 6))
  testthat::expect_equal(cut_offs$surgeons_in_full, rep(400, 6))
  # the full file is what the later steps get, not the short one
  testthat::expect_equal(nrow(readRDS(path_in("work", "puf_merged.rds"))),
                         400 * 11)
  # the certification dates come from whichever roster has them. The roster that
  # matches the paper may have none, as happened on December 27
  dated_paths <- list(
    repo = study_repo, cache = path_in("work", "puf_merged.rds"),
    abog = path_in("work", "abog_npi.csv"),
    abu = path_in("work", "abu_urps_npi.csv"), work_folder = path_in("work"),
    tables_folder = path_in("tables")
  )
  gated_2013 <- service_rows |>
    dplyr::filter(HCPCS_Cd == "57288", puf_year == 2013) |>
    dplyr::summarise(pct = 100 * sum(Tot_Srvcs[
      as.numeric(Rndrng_NPI) %% 2 == 1 & as.numeric(Rndrng_NPI) < 1e9 + 80
    ]) / sum(Tot_Srvcs)) |>
    dplyr::pull(pct)
  short_2023 <- short_published |>
    dplyr::filter(year == 2023) |>
    dplyr::summarise(pct = 100 * sum(n_services[
      specialty %in% c("URPS (OB/GYN)", "URPS (urology)")
    ]) / sum(n_services)) |>
    dplyr::pull(pct)
  date_check <- prepare_certification_years(
    dated_paths, path_in(c("abog_wrong.csv", "abog_right.csv")),
    short_published,
    tibble::tibble(year = c(2013, 2023),
                   certification_gated_pct = c(gated_2013, short_2023)),
    cut_off_years = 2018:2023, max_gap_points = 1, verbose = FALSE
  )
  testthat::expect_equal(date_check$chosen, c(FALSE, TRUE))
  testthat::expect_lt(date_check$worst_gap_points[2], 1e-6)
  testthat::expect_true(file.exists(
    path_in("work", "abog_certification_years.csv")
  ))
  # a later run without a match must not leave the old dates behind
  prepare_certification_years(
    dated_paths, path_in("abog_wrong.csv"), short_published,
    tibble::tibble(year = c(2013, 2023), certification_gated_pct = c(90, 90)),
    cut_off_years = 2018:2023, max_gap_points = 1, verbose = FALSE
  )
  testthat::expect_false(file.exists(
    path_in("work", "abog_certification_years.csv")
  ))
  testthat::expect_error(prepare_study_inputs(
    study_repo = study_repo, medicare_database = path_in("medicare.sqlite"),
    urology_roster = path_in("urology.csv"),
    abog_candidates = path_in("abog_wrong.csv"),
    work_folder = path_in("work_two"), published_volume = short_published,
    cms_counts = medicare_counts, cut_off_years = 2018:2023,
    tables_folder = path_in("checks"), expected_urology_npis = 40, verbose = FALSE
  ), "published")
  # nothing is left that a later step could use by mistake
  testthat::expect_false(file.exists(path_in("work_two", "abog_npi.csv")))
})
