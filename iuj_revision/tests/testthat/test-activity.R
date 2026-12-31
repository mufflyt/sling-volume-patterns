# Written before R/10_practice_activity.R. All rows are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)

# a small Medicare database with the table names used on the study drive
make_database <- function(part_b, part_d, service_lines = NULL, path = NULL) {
  connection <- DBI::dbConnect(RSQLite::SQLite(),
                               if (is.null(path)) ":memory:" else path)
  purrr::walk(2013:2023, function(year) {
    DBI::dbWriteTable(connection, paste0("medicare_part_b_", year), dplyr::filter(
      part_b, .data$year == .env$year
    ) |> dplyr::transmute(Rndrng_NPI = npi, Tot_Benes = patients,
                          Tot_Srvcs = patients * 2))
    # numbers stored as doubles, as in the real import
    DBI::dbWriteTable(connection, sprintf("MUP_DPR_RY25_P04_V10_DY%d_NPI",
                                          year - 2000), dplyr::filter(
      part_d, .data$year == .env$year
    ) |> dplyr::transmute(PRSCRBR_NPI = as.numeric(npi), Tot_Clms = claims))
    if (!is.null(service_lines)) {
      DBI::dbWriteTable(
        connection, paste0("medicare_part_b_by_service_", year),
        dplyr::filter(service_lines, .data$year == .env$year) |>
          dplyr::transmute(Rndrng_NPI = npi, HCPCS_Cd = code)
      )
    }
  })
  # look-alikes that must not be picked up
  DBI::dbWriteTable(connection, "medicare_part_b_2023_standardized",
                    tibble::tibble(npi = "1"))
  DBI::dbWriteTable(connection, "MUP_DPR_RY24_P04_V10_DY13_NPIBN",
                    tibble::tibble(Prscrbr_NPI = "1"))
  connection
}

toy_part_b <- dplyr::bind_rows(
  tidyr::expand_grid(npi = c("1001", "1002"), year = 2013:2023),
  tidyr::expand_grid(npi = "1003", year = 2013:2016),
  tidyr::expand_grid(npi = "1004", year = 2013:2015)
) |> dplyr::mutate(patients = 200)
toy_part_d <- dplyr::bind_rows(
  tidyr::expand_grid(npi = c("1001", "1002", "1003"), year = 2013:2023),
  tidyr::expand_grid(npi = "1004", year = 2013:2016)
) |> dplyr::mutate(claims = 50)
toy_slings <- tibble::tribble(
  ~Rndrng_NPI, ~puf_year, ~specialty_group, ~annual_sling_count,
  "1001", 2013L, "Urology", 20, "1001", 2022L, "Urology", 20, # still visible
  "1002", 2013L, "Urology", 12,        # still bills, slings not visible
  "1003", 2014L, "General OB/GYN", 14, # prescribes only
  "1004", 2013L, "General OB/GYN", 30, # nothing after 2016
  "1004", 2014L, "General OB/GYN", 30
)

testthat::test_that("one table a year is found and look-alikes are ignored", {
  connection <- make_database(toy_part_b, toy_part_d)
  on.exit(DBI::dbDisconnect(connection))
  part_d_tables <- find_year_tables(connection, "part_d", 2013:2023)
  testthat::expect_equal(part_d_tables$year, 2013:2023)
  testthat::expect_false(any(grepl("NPIBN", part_d_tables$table_name)))
  testthat::expect_equal(nrow(find_year_tables(connection, "part_b",
                                               2013:2023)), 11)
})

testthat::test_that("Hall of Shame: a missing or doubled year stops the run", {
  # a silent gap in the files would look like every doctor retiring that year
  connection <- make_database(toy_part_b, toy_part_d)
  on.exit(DBI::dbDisconnect(connection))
  DBI::dbWriteTable(connection, "MUP_DPR_RY23_P04_V10_DY21_NPI_csv_9",
                    tibble::tibble(PRSCRBR_NPI = 1, Tot_Clms = 1))
  testthat::expect_error(find_year_tables(connection, "part_d", 2013:2023),
                         "2021")
  DBI::dbExecute(connection, "DROP TABLE medicare_part_b_2020")
  testthat::expect_error(find_year_tables(connection, "part_b", 2013:2023),
                         "2020")
})

testthat::test_that("Hall of Shame: rows imported twice are counted once", {
  connection <- make_database(dplyr::bind_rows(toy_part_b, toy_part_b),
                              toy_part_d)
  on.exit(DBI::dbDisconnect(connection))
  DBI::dbWriteTable(connection, "medicare_part_b_2014_physicians_only",
                    tibble::tibble(Rndrng_NPI = "1", Tot_Benes = 1))
  activity <- read_medicare_activity(connection, "1001", 2013:2023, FALSE)
  testthat::expect_equal(nrow(activity), 11)
  testthat::expect_true(all(activity$is_billing))
})

testthat::test_that("each surgeon gets the right practice status", {
  connection <- make_database(toy_part_b, toy_part_d)
  on.exit(DBI::dbDisconnect(connection))
  activity <- read_medicare_activity(connection, unique(toy_slings$Rndrng_NPI),
                                     2013:2023, FALSE)
  status_rows <- define_persistence(toy_slings, 2013:2014, 2022:2023, FALSE) |>
    classify_practice(activity, 2022:2023, FALSE)
  testthat::expect_equal(as.character(status_rows$practice_status), c(
    "Slings still visible", "Billing Medicare, slings not visible",
    "Prescribing only", "No Medicare activity"
  ))
})

testthat::test_that("a surgeon with a visible sling must appear as billing", {
  connection <- make_database(dplyr::filter(toy_part_b, npi != "1002"),
                              toy_part_d)
  on.exit(DBI::dbDisconnect(connection))
  activity <- read_medicare_activity(connection, unique(toy_slings$Rndrng_NPI),
                                     2013:2023, FALSE)
  testthat::expect_error(check_activity_coverage(toy_slings, activity, 99,
                                                 FALSE), "sling")
})

testthat::test_that("follow-up counts only years that have happened", {
  connection <- make_database(toy_part_b, toy_part_d)
  on.exit(DBI::dbDisconnect(connection))
  activity <- read_medicare_activity(connection, unique(toy_slings$Rndrng_NPI),
                                     2013:2023, FALSE)
  late_leaver <- dplyr::add_row(toy_slings, Rndrng_NPI = "1002",
                                puf_year = 2021L, specialty_group = "Urology",
                                annual_sling_count = 11)
  follow_up <- summarise_years_after(
    late_leaver, c("1002", "1003", "1004"), activity, 5, 2023, FALSE
  )
  testthat::expect_equal(follow_up$n_physicians, c(3, 3, 2, 2, 2))
  testthat::expect_equal(follow_up$n_no_activity[follow_up$years_after == 3], 1)
})

testthat::test_that("hidden counts cannot be worked out from the total", {
  counts <- tibble::tibble(
    practice_status = c("a", "b", "c", "d"), n_all = c(100, 80, 25, 19),
    n_urology = c(60, 50, 5, 12), n_obgyn = c(40, 30, 20, 7)
  )
  hidden <- hide_small_table(counts, c("n_urology", "n_obgyn"), 11)
  is_hidden <- purrr::map(hidden[c("n_urology", "n_obgyn")],
                          ~ .x %in% c("<11", "hidden"))
  testthat::expect_equal(is_hidden$n_urology, is_hidden$n_obgyn)
  testthat::expect_true(sum(is_hidden$n_urology) != 1)
  testthat::expect_equal(hidden$n_urology[1], "60")
})

testthat::test_that("the kinds of work come from the listed codes", {
  service_lines <- tibble::tribble(
    ~npi, ~year, ~code, "1002", 2022, "51715", "1002", 2023, "99213",
    "1001", 2023, "57260", "1002", 2013, "57288"
  )
  connection <- make_database(toy_part_b, toy_part_d, service_lines)
  on.exit(DBI::dbDisconnect(connection))
  work_rows <- read_kinds_of_work(connection, c("1001", "1002"), 2022:2023,
                                  FALSE)
  testthat::expect_setequal(
    paste(work_rows$Rndrng_NPI, work_rows$kind_of_work),
    c("1002 Urethral bulking", "1002 Office visits", "1001 Prolapse repair")
  )
})

testthat::test_that("the whole activity step runs on the study's own code", {
  study_repo <- Sys.getenv("SLING_REPO")
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  set.seed(57288)
  input_folder <- tempfile("activity")
  dir.create(file.path(input_folder, "doctor_files"), recursive = TRUE)
  path_in <- function(...) file.path(input_folder, ...)
  physicians <- tibble::tibble(
    npi = as.character(1000000000 + 1:600),
    last_sling = sample(c(2014:2021, 2030), 600, TRUE, c(rep(0.09, 8), 0.28)),
    practice = ifelse(last_sling == 2030, "bills",
                      sample(c("bills", "prescribes", "left"), 600, TRUE,
                             c(0.6, 0.15, 0.25)))
  )
  person_years <- tidyr::expand_grid(physicians, year = 2013:2023)
  person_years |>
    dplyr::filter(year <= last_sling) |>
    dplyr::transmute(
      Rndrng_NPI = npi, puf_year = year, Rndrng_Prvdr_Ent_Cd = "I",
      Rndrng_Prvdr_Type = ifelse(as.numeric(npi) %% 2 == 0, "Urology",
                                 "Obstetrics & Gynecology"),
      Rndrng_Prvdr_RUCA = c(1, 1, 2, 5, 1, 9)[as.numeric(npi) %% 6 + 1],
      Rndrng_Prvdr_State_Abrvtn = "CO", HCPCS_Cd = "57288",
      Place_Of_Srvc = "F", Tot_Srvcs = 11 + stats::rpois(dplyr::n(), 7),
      Tot_Benes = Tot_Srvcs, Avg_Mdcr_Alowd_Amt = 640
    ) |>
    saveRDS(path_in("cache.rds"))
  readr::write_csv(tibble::tibble(
    NPI = physicians$npi, gndr = rep(c("M", "F", "M"), 200),
    Grd_yr = rep(1970:1999, 20)
  ), path_in("doctor_files", "archive_2014.csv"))
  readr::write_csv(tibble::tibble(npi = "1999999999", subspecialty = "x"),
                   path_in("abog.csv"))
  readr::write_csv(tibble::tibble(npi = "1999999998"), path_in("abu.csv"))
  connection <- make_database(
    part_b = person_years |>
      dplyr::filter(year <= last_sling | practice == "bills") |>
      dplyr::mutate(patients = 150),
    part_d = person_years |>
      dplyr::filter(year <= last_sling + 1 | practice != "left") |>
      dplyr::mutate(claims = 40),
    service_lines = person_years |>
      dplyr::filter(year <= last_sling | practice == "bills") |>
      dplyr::mutate(code = "99213"),
    path = path_in("medicare.sqlite")
  )
  DBI::dbDisconnect(connection)
  activity_inputs <- list(
    repo = study_repo, cache = path_in("cache.rds"), raw_folder = input_folder,
    abog = path_in("abog.csv"), abu = path_in("abu.csv"),
    certyear = path_in("none.csv"), work_folder = path_in("work"),
    tables_folder = path_in("tables"),
    doctor_archives = path_in("doctor_files"),
    medicare_database = path_in("medicare.sqlite")
  )
  testthat::expect_named(
    run_activity_analysis(activity_inputs, "check", FALSE), "coverage"
  )
  trial_tables <- run_activity_analysis(activity_inputs, "trial", FALSE)
  full_tables <- run_activity_analysis(activity_inputs, "full", FALSE)
  # the planted truth is recovered
  truth <- physicians |>
    dplyr::filter(last_sling < 2022) |>
    dplyr::count(practice)
  status_rows <- full_tables$practice_status
  testthat::expect_equal(
    status_rows$n_all[status_rows$practice_status == "No Medicare activity" &
                        status_rows$years_checked == "2022 to 2023"],
    # those who left in 2021 still prescribed in 2022
    as.character(sum(physicians$practice == "left" &
                       physicians$last_sling < 2021))
  )
  if (Sys.getenv("SHOW_TABLES") != "") {
    purrr::walk(full_tables, ~ print(as.data.frame(.x)))
  }
  testthat::expect_true(all(purrr::map_int(full_tables, nrow) < 60))
  testthat::expect_equal(
    length(list.files(path_in("tables", "generalists", "activity"), "csv$")),
    length(full_tables)
  )
})
