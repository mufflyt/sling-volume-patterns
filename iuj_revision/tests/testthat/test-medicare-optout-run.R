# The opt-out check from files to a table. Every doctor is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")

write_optout_inputs <- function() {
  input_folder <- tempfile("optout_run")
  dir.create(file.path(input_folder, "lists"), recursive = TRUE)
  path_in <- function(...) file.path(input_folder, ...)
  set.seed(57288)
  # 1 to 200 still bill; 201 to 300 stopped, and 40 of those opted out
  physicians <- tibble::tibble(
    position = 1:300, npi = as.character(1000000000 + position),
    has_left = position > 200, opted_out = position %in% 201:240
  )
  sling_years <- tidyr::expand_grid(physicians, year = 2013:2014)
  saveRDS(dplyr::transmute(
    sling_years, Rndrng_NPI = .data$npi, puf_year = .data$year,
    Rndrng_Prvdr_Ent_Cd = "I",
    Rndrng_Prvdr_Type = ifelse(.data$position %% 2 == 0, "Urology",
                               "Obstetrics & Gynecology"),
    Rndrng_Prvdr_RUCA = 1, Rndrng_Prvdr_State_Abrvtn = "CO",
    HCPCS_Cd = "57288", Place_Of_Srvc = "F",
    Tot_Srvcs = 11 + stats::rpois(dplyr::n(), 7), Tot_Benes = .data$Tot_Srvcs,
    Avg_Mdcr_Alowd_Amt = 640
  ), path_in("cache.rds"))
  readr::write_csv(tibble::tibble(npi = "1999999999", subspecialty = "x"),
                   path_in("abog.csv"))
  readr::write_csv(tibble::tibble(npi = "1999999998"), path_in("abu.csv"))
  connection <- DBI::dbConnect(RSQLite::SQLite(), path_in("medicare.sqlite"))
  on.exit(DBI::dbDisconnect(connection))
  purrr::walk(2013:2023, function(year) {
    active <- dplyr::filter(physicians, !.data$has_left | year < 2016)
    DBI::dbWriteTable(connection, paste0("medicare_part_b_", year),
                      tibble::tibble(Rndrng_NPI = active$npi, Tot_Benes = 90,
                                     Tot_Srvcs = 180))
    DBI::dbWriteTable(connection, sprintf("MUP_DPR_RY25_P04_V10_DY%d_NPI",
                                          year - 2000),
                      tibble::tibble(PRSCRBR_NPI = as.numeric(active$npi),
                                     Tot_Clms = 30))
  })
  # two monthly lists, with 200 doctors who are not in the study
  listed <- c(physicians$npi[physicians$opted_out],
              as.character(1500000000 + 1:200))
  purrr::walk(c("2023-04", "2023-05"), function(month) {
    readr::write_csv(
      tibble::tibble(npi = listed, `Optout Effective Date` = "02/01/2017",
                     `Optout End Date` = "02/01/2025"),
      path_in("lists", paste0("optout_", month, ".csv"))
    )
  })
  list(
    repo = study_repo, cache = path_in("cache.rds"), abog = path_in("abog.csv"),
    abu = path_in("abu.csv"), work_folder = path_in("work"),
    tables_folder = path_in("tables"),
    medicare_database = path_in("medicare.sqlite"), lists = path_in("lists")
  )
}

testthat::test_that("the opt-out check runs from files to a table", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  inputs <- write_optout_inputs()
  list_sizes <- run_optout_check(inputs, inputs$lists, "check",
                                 verbose = FALSE)
  testthat::expect_equal(list_sizes$n_rows, c(240L, 240L))
  trial_table <- run_optout_check(inputs, inputs$lists, "trial",
                                  verbose = FALSE)
  testthat::expect_equal(sum(as.numeric(trial_table$n_group)), 150)
  # the numbers must be the paper's before anything is looked up
  testthat::expect_error(
    run_optout_check(inputs, inputs$lists, "full", verbose = FALSE),
    "Found 300 generalists, 100 with no Medicare activity"
  )
  full_table <- run_optout_check(inputs, inputs$lists, "full", c(300, 100),
                                 verbose = FALSE)
  testthat::expect_equal(full_table$practice_status, status_levels[c(2, 4)])
  testthat::expect_equal(full_table$n_opted_out_in_window, c("0", "40"))
  saved_table <- readr::read_file(file.path(
    inputs$tables_folder, "generalists", "activity", "opted_out.csv"
  ))
  testthat::expect_no_match(saved_table, "1[05]0{3}")
})
