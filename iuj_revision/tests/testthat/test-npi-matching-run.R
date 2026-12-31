# The rematching from files to tables. Every person and number is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")
short_names_path <- testthat::test_path("..", "..", "inputs",
                                        "common_short_names.csv")
urogynecology <- "Female Pelvic Medicine & Reconstructive Surgery"

write_matching_inputs <- function() {
  # 60 OB/GYNs and 30 urologists, all doing slings in both years. The old
  # matching missed OB/GYNs 1 to 12, who are certified; 13 and 14 are a tie
  input_folder <- tempfile("npi_matching_")
  dir.create(input_folder)
  path_in <- function(file_name) file.path(input_folder, file_name)
  letters_for <- function(position) {
    paste0(LETTERS[1 + position %/% 26], LETTERS[1 + position %% 26])
  }
  people <- tibble::tibble(
    position = 1:90, npi = as.character(1e9 + 1000 + .data$position),
    is_obgyn = .data$position <= 60,
    first = paste0("FIRST", letters_for(.data$position)),
    last = paste0("LAST", letters_for(.data$position)),
    is_certified = .data$position <= 40
  )
  sling_rows <- tidyr::expand_grid(people, puf_year = 2013:2023) |>
    dplyr::transmute(
      Rndrng_NPI = .data$npi,
      Rndrng_Prvdr_Type = ifelse(.data$is_obgyn, "Obstetrics & Gynecology",
                                 "Urology"),
      Rndrng_Prvdr_Ent_Cd = "I", Rndrng_Prvdr_State_Abrvtn = "CO",
      HCPCS_Cd = "57288", Place_Of_Srvc = "F", Tot_Benes = 20, Tot_Srvcs = 21,
      Avg_Mdcr_Alowd_Amt = 640, .data$puf_year
    )
  saveRDS(sling_rows, path_in("puf_merged.rds"))
  obgyns <- dplyr::filter(people, .data$is_obgyn)
  roster <- obgyns |>
    dplyr::transmute(
      abog_id = as.character(.data$position), .data$first,
      middle = NA_character_, .data$last, suffix = NA_character_,
      honorific = "MD", city = "Denver", state = "CO",
      startdate = "2008-12-01T00:00:00Z",
      sub1startdate = ifelse(.data$is_certified, "2013-06-01T00:00:00Z", NA),
      subspecialty = ifelse(.data$is_certified, urogynecology, "Generalist"),
      npi = ifelse(.data$position <= 14, NA_character_, .data$npi)
    )
  second_person <- roster |>
    dplyr::filter(.data$abog_id %in% c("13", "14")) |>
    dplyr::mutate(abog_id = paste0("9", .data$abog_id),
                  subspecialty = "Generalist",
                  startdate = "2009-12-01T00:00:00Z")
  readr::write_csv(dplyr::bind_rows(roster, second_person),
                   path_in("board_list.csv"))
  readr::write_csv(dplyr::filter(roster, !is.na(.data$npi)) |>
                     dplyr::select("npi", "subspecialty"), path_in("abog.csv"))
  readr::write_csv(tibble::tibble(npi = "1999999999"), path_in("abu.csv"))
  connection <- DBI::dbConnect(RSQLite::SQLite(), path_in("medicare.sqlite"))
  purrr::walk(2013:2023, function(year) {
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_by_service_", year),
      dplyr::transmute(
        people, Rndrng_NPI = .data$npi,
        Rndrng_Prvdr_Last_Org_Name = .data$last,
        Rndrng_Prvdr_First_Name = .data$first, Rndrng_Prvdr_MI = NA_character_,
        Rndrng_Prvdr_Crdntls = "M.D.", Rndrng_Prvdr_City = "Denver",
        Rndrng_Prvdr_State_Abrvtn = "CO", HCPCS_Cd = "57288"
      )
    )
  })
  DBI::dbDisconnect(connection)
  dir.create(path_in("doctors"))
  readr::write_csv(dplyr::transmute(
    people, NPI = .data$npi, `Graduation year` = "2001", Gender = "F"
  ), path_in("doctors/doctors.csv"))
  licence_columns <- stats::setNames(
    rep(list(NA_character_), 15),
    paste0("Provider License Number State Code_", 1:15)
  )
  tibble::tibble(
    NPI = people$npi, `Provider Last Name (Legal Name)` = people$last,
    `Provider First Name` = people$first, `Provider Middle Name` = NA,
    `Provider Name Suffix Text` = NA, `Provider Credential Text` = "MD",
    `Provider Other Last Name` = NA, `Provider Other First Name` = NA,
    `Provider Other Middle Name` = NA,
    `Provider Enumeration Date` = "05/23/2006",
    `Provider Business Practice Location Address City Name` = "DENVER",
    `Provider Business Practice Location Address State Name` = "CO",
    `Provider Business Mailing Address City Name` = "DENVER",
    `Provider Business Mailing Address State Name` = "CO",
    `Healthcare Provider Taxonomy Code_1` = ifelse(
      people$is_obgyn, "207V00000X", "208800000X"
    ), !!!licence_columns, !!!stats::setNames(
      rep(list(NA_character_), 14),
      paste0("Healthcare Provider Taxonomy Code_", 2:15)
    )
  ) |>
    readr::write_csv(path_in("npidata_pfile_made_up.csv"), na = "")
  list(
    paths = list(
      repo = study_repo, cache = path_in("puf_merged.rds"),
      abog = path_in("abog.csv"), abu = path_in("abu.csv"),
      work_folder = path_in("work"), tables_folder = path_in("tables"),
      doctor_archives = path_in("doctors"),
      medicare_database = path_in("medicare.sqlite")
    ),
    roster = path_in("board_list.csv"),
    nppes = path_in("npidata_pfile_made_up.csv"),
    totals = c(90, sum(sling_rows$Tot_Srvcs)), people = people
  )
}
run_fake <- function(fake, step, known_rise = 0, roster = fake$roster) {
  run_npi_matching(
    input_paths = fake$paths, roster_path = roster, nppes_path = fake$nppes,
    step = step, known_totals = fake$totals, known_rise = known_rise,
    short_names = short_names_path, verbose = FALSE
  )
}
pct_in <- function(written, wanted_version) {
  written$urogynecologist_shares |>
    dplyr::filter(.data$version == wanted_version, .data$year == 2023) |>
    dplyr::pull("pct")
}

tables_in <- function(fake, ...) {
  file.path(fake$paths$tables_folder, "npi_validation", ...)
}
private_in <- function(fake, ...) {
  file.path(fake$paths$work_folder, "npi_validation", ...)
}

testthat::test_that("check and trial run before anything is reported", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_matching_inputs()
  testthat::expect_true(run_fake(fake, "check"))
  testthat::expect_false(dir.exists(fake$paths$tables_folder))
  run_fake(fake, "trial")
  testthat::expect_equal(list.files(tables_in(fake, "trial")),
                         "decision_counts.csv")
  testthat::expect_false(dir.exists(fake$paths$work_folder))
})

testthat::test_that("full reports, leaves inputs alone, and nobody is looked up yet", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_matching_inputs()
  input_folder <- dirname(fake$roster)
  hash_inputs <- function() {
    tools::md5sum(setdiff(list.files(input_folder, full.names = TRUE),
                          c(fake$paths$work_folder, fake$paths$tables_folder,
                            list.dirs(input_folder))))
  }
  inputs_before <- hash_inputs()
  written <- run_fake(fake, "full")
  testthat::expect_equal(hash_inputs(), inputs_before)
  # 26 of 90 before, 38 now, and 2 ties that could be certified
  testthat::expect_equal(pct_in(written, "As in the paper"), 100 * 26 / 90)
  testthat::expect_equal(
    pct_in(written, "Settled links changed, open links as in the paper"),
    100 * 38 / 90
  )
  # every year is alike here, so nobody can move the rise
  testthat::expect_equal(written$rise_limits$highest_rise, c(0, 0))
  # what leaves the computer has no name or provider number
  all_text <- unlist(purrr::map(
    list.files(tables_in(fake), "csv$", full.names = TRUE), readLines
  ))
  testthat::expect_false(any(stringr::str_detect(
    all_text, "\\b1\\d{9}\\b|LAST[A-Z]|FIRST[A-Z]"
  )))
  testthat::expect_true(all(c("The board's list", "Code and plans",
                              "NPI registry") %in% written$frozen_files$item))
  # Hall of Shame: the code in R/ was missing from this list
  testthat::expect_true(all(c("27_npi_matching.R", "NPI_MATCHING_PLAN.md",
                              "run_npi_matching.R") %in%
                              written$frozen_files$file_name))
  # the ledger has every candidate, and stays private
  ledger <- readr::read_csv(private_in(fake, "ledger.csv"),
                            show_col_types = FALSE)
  testthat::expect_equal(nrow(ledger), 62)
  testthat::expect_equal(sum(ledger$was_old_link), 46)
  testthat::expect_false("ledger.csv" %in%
                           list.files(fake$paths$tables_folder,
                                      recursive = TRUE))
  # a second run must not wipe a sheet that is being filled in
  testthat::expect_error(run_fake(fake, "full"), "Already there")
  # nobody is looked up yet
  testthat::expect_false(any(stringr::str_detect(
    list.files(private_in(fake), recursive = TRUE), "reviewer"
  )))
  testthat::expect_equal(hash_inputs(), inputs_before)
})

testthat::test_that("an input that changes during the run stops the report", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_matching_inputs()
  real_gather <- gather_surgeons
  on.exit(assign("gather_surgeons", real_gather, envir = globalenv()))
  assign("gather_surgeons", function(...) {
    cat("9999,,,,,,,,,,,\n", file = fake$roster, append = TRUE)
    real_gather(...)
  }, envir = globalenv())
  testthat::expect_error(run_fake(fake, "full"), "Changed since it was frozen")
  testthat::expect_false(dir.exists(fake$paths$tables_folder))
  testthat::expect_false(dir.exists(fake$paths$work_folder))
})

testthat::test_that("Hall of Shame: a list of matched people only is refused", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_matching_inputs()
  matched_only <- tempfile(fileext = ".csv")
  readr::read_csv(fake$roster, show_col_types = FALSE,
                  col_types = readr::cols(.default = "c")) |>
    dplyr::filter(!is.na(.data$npi)) |>
    readr::write_csv(matched_only)
  testthat::expect_error(run_fake(fake, "check", roster = matched_only),
                         "only people who already have an NPI")
})

testthat::test_that("another rise than the reported one stops the run", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_matching_inputs()
  testthat::expect_error(run_fake(fake, "full", known_rise = 16.4),
                         "not the 16.4")
  testthat::expect_false(dir.exists(fake$paths$tables_folder))
})
