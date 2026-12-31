# Written before R/12_comparison_procedures.R. All rows are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)

# every physician is active every year unless rows are dropped below
make_comparison_database <- function(active_rows, work_rows) {
  connection <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  purrr::walk(2013:2023, function(year) {
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_", year),
      dplyr::filter(active_rows, .data$year == .env$year) |>
        dplyr::transmute(Rndrng_NPI = npi, Rndrng_Prvdr_Type = type,
                         Tot_Benes = patients)
    )
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_by_service_", year),
      dplyr::filter(work_rows, .data$year == .env$year) |>
        dplyr::transmute(Rndrng_NPI = npi, HCPCS_Cd = code,
                         Place_Of_Srvc = place, Tot_Benes = 12,
                         Tot_Srvcs = services, Avg_Mdcr_Alowd_Amt = 100)
    )
  })
  connection
}

toy_active <- tidyr::expand_grid(
  tibble::tribble(~npi, ~type,
                  "1001", "Urology", "1002", "Urology",
                  "2001", "Obstetrics & Gynecology",
                  "3001", "Family Practice"),
  year = 2013:2023
) |>
  dplyr::mutate(patients = 200)
toy_work <- tibble::tribble(
  ~npi, ~year, ~code, ~place, ~services,
  "1001", 2013, "57288", "F", 12, "1001", 2013, "57288", "O", 15,
  "1001", 2014, "52287", "O", 20, "1002", 2013, "57240", "F", 11,
  "1002", 2013, "57282", "F", 13, "2001", 2015, "57288", "F", 30,
  "3001", 2013, "99213", "O", 99
)

testthat::test_that("active physicians get one row a year in one group", {
  connection <- make_comparison_database(toy_active, toy_work)
  on.exit(DBI::dbDisconnect(connection))
  active_rows <- read_active_physicians(connection, 2013:2023, "1002", FALSE)
  testthat::expect_equal(nrow(active_rows), 33)
  testthat::expect_setequal(
    unique(paste(active_rows$physician_id, active_rows$physician_group)),
    c("1001 General urology", "1002 Urogynecology", "2001 General OB/GYN")
  )
})

testthat::test_that("places and codes of one procedure are joined", {
  connection <- make_comparison_database(toy_active, toy_work)
  on.exit(DBI::dbDisconnect(connection))
  work_rows <- read_procedure_work(connection, 2013:2023, FALSE)
  sling_2013 <- dplyr::filter(work_rows, .data$procedure == "Sling",
                              .data$year == 2013)
  testthat::expect_equal(sling_2013$n_services, 27)
  prolapse_2013 <- dplyr::filter(work_rows, .data$procedure ==
                                   "Prolapse repair")
  testthat::expect_equal(prolapse_2013$n_services, 24)
  testthat::expect_false("3001" %in% work_rows$physician_id)
})

testthat::test_that("Hall of Shame: rows imported twice are counted once", {
  connection <- make_comparison_database(
    dplyr::bind_rows(toy_active, toy_active),
    dplyr::bind_rows(toy_work, toy_work)
  )
  on.exit(DBI::dbDisconnect(connection))
  testthat::expect_equal(
    nrow(read_active_physicians(connection, 2013:2023, "1002", FALSE)), 33
  )
  work_rows <- read_procedure_work(connection, 2013:2023, FALSE)
  testthat::expect_equal(sum(work_rows$n_services[
    work_rows$procedure == "Sling"
  ]), 57)
})

testthat::test_that("Hall of Shame: two specialties in one year stop the run", {
  # one doctor in two groups would be counted twice in the denominator
  connection <- make_comparison_database(
    dplyr::bind_rows(toy_active, tibble::tibble(
      npi = "1001", type = "Obstetrics & Gynecology", year = 2013,
      patients = 200
    )), toy_work
  )
  on.exit(DBI::dbDisconnect(connection))
  testthat::expect_error(
    read_active_physicians(connection, 2013:2023, "1002", FALSE), "duplicate"
  )
})

testthat::test_that("a sling surgeon missing from the active list stops it", {
  connection <- make_comparison_database(toy_active, toy_work)
  on.exit(DBI::dbDisconnect(connection))
  active_rows <- read_active_physicians(connection, 2013:2023, "1002", FALSE)
  cohort_rows <- tibble::tibble(Rndrng_NPI = c("1001", "9999"),
                                puf_year = 2013L)
  testthat::expect_error(check_active_coverage(cohort_rows, active_rows, 95,
                                               FALSE), "50")
  testthat::expect_equal(check_active_coverage(cohort_rows[1, ], active_rows,
                                               95, FALSE)$pct_found, 100)
})

testthat::test_that("absence of a visible procedure is a zero, not a gap", {
  connection <- make_comparison_database(toy_active, toy_work)
  on.exit(DBI::dbDisconnect(connection))
  physician_years <- build_procedure_years(
    read_active_physicians(connection, 2013:2023, "1002", FALSE),
    read_procedure_work(connection, 2013:2023, FALSE)
  )
  testthat::expect_equal(nrow(physician_years),
                         33 * length(comparison_codes))
  testthat::expect_equal(sum(physician_years$is_visible), 4)
  testthat::expect_false(anyNA(physician_years$is_visible))
})

testthat::test_that("small counts are hidden with their percentages", {
  shown_rows <- tibble::tibble(
    physician_group = "General urology", procedure = "Sling",
    year = 2013:2014, n_active = 1000, n_visible = c(5, 50)
  ) |>
    hide_small_participation()
  testthat::expect_equal(shown_rows$n_visible, c("<11", "50"))
  testthat::expect_equal(shown_rows$pct_visible, c("hidden", "5.00"))
})

# slings fall by 10% a year, botulinum toxin rises by 10%, prolapse as slings
set.seed(57288)
simulated_years <- tidyr::expand_grid(
  physician_id = as.character(1:3000), year = 2013:2023,
  procedure = c("Sling", "Prolapse repair", "Bladder botulinum toxin")
) |>
  dplyr::mutate(
    physician_group = "General urology", n_patients = 200, n_services = 0,
    is_visible = stats::rbinom(dplyr::n(), 1, dplyr::if_else(
      .data$procedure == "Bladder botulinum toxin",
      0.05 * 1.1^(.data$year - 2013), 0.12 * 0.9^(.data$year - 2013)
    ))
  )

testthat::test_that("the yearly change is recovered", {
  yearly_change <- fit_yearly_change(simulated_years, 0.95, FALSE) |>
    dplyr::filter(.data$model == "Year only")
  sling_row <- dplyr::filter(yearly_change, .data$procedure == "Sling")
  testthat::expect_lt(abs(sling_row$risk_ratio - 0.9), 0.02)
  testthat::expect_true(sling_row$can_be_read)
})

testthat::test_that("slings are told apart from toxin but not from prolapse", {
  contrasts <- fit_sling_contrasts(simulated_years, 0.95, FALSE)
  toxin_row <- dplyr::filter(contrasts, .data$compared_with ==
                               "Bladder botulinum toxin")
  prolapse_row <- dplyr::filter(contrasts, .data$compared_with ==
                                  "Prolapse repair")
  testthat::expect_lt(abs(toxin_row$ratio_of_ratios - 0.9 / 1.1), 0.03)
  testthat::expect_lt(toxin_row$conf_high, 1)
  testthat::expect_true(prolapse_row$conf_low < 1 & prolapse_row$conf_high > 1)
})

testthat::test_that("Hall of Shame: a procedure hardly done is not modelled", {
  # gynecologists rarely inject bladder toxin; a ratio from 3 cases misleads
  rare_years <- dplyr::mutate(simulated_years, is_visible = dplyr::if_else(
    .data$procedure == "Bladder botulinum toxin",
    as.integer(.data$physician_id %in% c("1", "2") & .data$year == 2015),
    .data$is_visible
  ))
  yearly_change <- fit_yearly_change(rare_years, 0.95, FALSE)
  testthat::expect_false(any(yearly_change$can_be_read[
    yearly_change$procedure == "Bladder botulinum toxin"
  ]))
  testthat::expect_true(all(is.na(yearly_change$risk_ratio[
    yearly_change$procedure == "Bladder botulinum toxin"
  ])))
  testthat::expect_false("Bladder botulinum toxin" %in%
                           fit_sling_contrasts(rare_years, 0.95,
                                               FALSE)$compared_with)
})

testthat::test_that("the urogynecology share is computed per procedure", {
  share_rows <- tidyr::expand_grid(
    year = 2013:2023, physician_group = c("Urogynecology", "General urology")
  ) |>
    dplyr::mutate(procedure = "Sling", physician_id = .data$physician_group,
                  n_services = dplyr::if_else(
                    .data$physician_group == "Urogynecology",
                    50 + 2 * (.data$year - 2013), 50 - 2 * (.data$year - 2013)
                  ), is_visible = 1L)
  shares <- summarise_urogynecology_share(share_rows)
  testthat::expect_equal(shares$pct_urogynecology[shares$year == 2023], 70)
  testthat::expect_equal(unique(round(shares$points_per_year, 6)), 2)
})

testthat::test_that("the whole run works on a small made-up study", {
  study_repo <- Sys.getenv("SLING_REPO")
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  work_folder <- withr::local_tempdir()
  physician_ids <- as.character(1000000001:1000000900)
  set.seed(2)
  active_rows <- tidyr::expand_grid(npi = physician_ids, year = 2013:2023) |>
    dplyr::mutate(type = dplyr::if_else(.data$npi <= "1000000600", "Urology",
                                        "Obstetrics & Gynecology"),
                  patients = 300)
  work_rows <- tidyr::expand_grid(
    active_rows, code = c("57288", "57240", "52287", "52000")
  ) |>
    dplyr::filter(stats::runif(dplyr::n()) < dplyr::if_else(
      .data$code == "52287", 0.1, 0.25 * 0.9^(.data$year - 2013)
    )) |>
    dplyr::mutate(place = "F", services = 14)
  database_path <- file.path(work_folder, "medicare.sqlite")
  memory_connection <- make_comparison_database(active_rows, work_rows)
  file_connection <- DBI::dbConnect(RSQLite::SQLite(), database_path)
  RSQLite::sqliteCopyDatabase(memory_connection, file_connection)
  DBI::dbDisconnect(memory_connection)
  DBI::dbDisconnect(file_connection)
  work_rows |>
    dplyr::filter(.data$code == "57288") |>
    dplyr::transmute(
      Rndrng_NPI = npi, Rndrng_Prvdr_Ent_Cd = "I", Rndrng_Prvdr_Type = type,
      Rndrng_Prvdr_State_Abrvtn = "CO", HCPCS_Cd = code, Place_Of_Srvc = "F",
      Tot_Benes = 14, Tot_Srvcs = services, Avg_Mdcr_Alowd_Amt = 500,
      puf_year = as.integer(year), Rndrng_Prvdr_RUCA = "1"
    ) |>
    saveRDS(file.path(work_folder, "cache.rds"))
  readr::write_csv(tibble::tibble(
    npi = physician_ids[601:700], name = paste("Doctor", 601:700),
    first_name = "A", last_name = paste0("B", 601:700), state = "CO",
    subspecialty = "Female Pelvic Medicine and Reconstructive Surgery"
  ), file.path(work_folder, "abog.csv"))
  readr::write_csv(tibble::tibble(
    npi = physician_ids[1:100], abu_name = paste("Doctor", 1:100), state = "CO"
  ), file.path(work_folder, "abu.csv"))
  comparison_tables <- run_comparison_analysis(list(
    repo = study_repo, cache = file.path(work_folder, "cache.rds"),
    abog = file.path(work_folder, "abog.csv"),
    abu = file.path(work_folder, "abu.csv"), certyear = "none",
    work_folder = work_folder, tables_folder = work_folder,
    medicare_database = database_path
  ), "full", FALSE)
  testthat::expect_equal(min(comparison_tables$coverage$pct_found), 100)
  toxin_row <- dplyr::filter(
    comparison_tables$sling_contrasts,
    .data$physician_group == "General urology",
    .data$compared_with == "Bladder botulinum toxin"
  )
  testthat::expect_lt(toxin_row$conf_high, 1)
  testthat::expect_setequal(
    list.files(file.path(work_folder, "comparison")),
    paste0(names(comparison_tables), ".csv")
  )
})
