# ALL_PHYSICIAN_TYPES_PLAN.md. Written before the code. Every doctor is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-4].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")
undefined <- "Undefined Physician type"
gynecology <- "Obstetrics & Gynecology"

sling_row <- function(npi, data_year, listed_type, services = 20, fee = 600,
                      entity = "I", place = "F") {
  tibble::tibble(
    Rndrng_NPI = npi, puf_year = as.integer(data_year),
    Rndrng_Prvdr_Type = listed_type, Rndrng_Prvdr_Ent_Cd = entity,
    Rndrng_Prvdr_State_Abrvtn = "CO", HCPCS_Cd = "57288",
    Place_Of_Srvc = place, Tot_Srvcs = services, Tot_Benes = services,
    Avg_Mdcr_Alowd_Amt = fee
  )
}
no_types <- tibble::tibble(Rndrng_NPI = character(), year = integer(),
                           listed_type = character())
settle <- function(sling_rows, provider_types = no_types, obgyn = character(),
                   urology = character()) {
  settle_physician_types(sling_rows, provider_types, obgyn, urology, FALSE)
}

testthat::test_that("a missed year takes the doctor's nearest known type", {
  settled <- settle(dplyr::bind_rows(
    sling_row("1", 2013, gynecology), sling_row("1", 2020, "Urology"),
    sling_row("1", 2022, undefined), sling_row("1", 2014, undefined)
  ))
  testthat::expect_equal(settled$Rndrng_Prvdr_Type,
                         c(gynecology, "Urology", "Urology", gynecology))
  testthat::expect_equal(settled$placed_by[1], "Listed by Medicare")
  testthat::expect_equal(settled$placed_by[3], "Same doctor, another year")
  testthat::expect_equal(settled$first_listed_type[3], undefined)
})

testthat::test_that("two equally near years give the earlier one", {
  settled <- settle(dplyr::bind_rows(
    sling_row("1", 2015, "Urology"), sling_row("1", 2017, gynecology),
    sling_row("1", 2016, undefined)
  ))
  testthat::expect_equal(settled$Rndrng_Prvdr_Type[3], "Urology")
})

testthat::test_that("Medicare's file by provider also gives the type", {
  settled <- settle(
    sling_row("1", 2022, undefined),
    tibble::tibble(Rndrng_NPI = "1", year = c(2018L, 2022L),
                   listed_type = c("Urology", undefined)),
    obgyn = "1"
  )
  # the doctor's own record comes before the board list
  testthat::expect_equal(settled$Rndrng_Prvdr_Type, "Urology")
})

testthat::test_that("the board lists come next, then other physicians", {
  settled <- settle(dplyr::bind_rows(
    sling_row("1", 2022, undefined), sling_row("2", 2022, undefined),
    sling_row("3", 2022, "General Surgery")
  ), obgyn = "1", urology = "2")
  testthat::expect_equal(settled$Rndrng_Prvdr_Type,
                         c(gynecology, "Urology", "Other physician"))
  testthat::expect_equal(settled$first_listed_type[3], "General Surgery")
  testthat::expect_equal(settled$placed_by, c(
    "Board list", in_paper_kind, "Other physicians"
  ))
})

testthat::test_that("Hall of Shame: the urology list was already counted", {
  # the study's code counts everyone on this list, even one Medicare lists as a
  # nurse or, in another year, as an OB/GYN, so nothing may be added or lost
  settled <- settle(dplyr::bind_rows(
    sling_row("1", 2022, "Nurse Practitioner"), sling_row("1", 2021, undefined),
    sling_row("1", 2020, gynecology)
  ), obgyn = "1", urology = "1")
  testthat::expect_equal(settled$Rndrng_Prvdr_Type,
                         c("Urology", "Urology", gynecology))
  testthat::expect_equal(nrow(count_added_rows(settled, "placed_by")), 0)
})

testthat::test_that("Hall of Shame: assistants and organizations stay out", {
  settled <- settle(dplyr::bind_rows(
    sling_row("1", 2022, "Physician Assistant"),
    sling_row("2", 2022, "Nurse Practitioner"),
    sling_row("3", 2022, "Ambulatory Surgical Center", entity = "O"),
    sling_row("4", 2022, "Certified Registered Nurse Anesthetist (CRNA)"),
    # an organization can carry the same label
    sling_row("5", 2022, undefined, entity = "O"),
    sling_row("6", 2022, "Anesthesiology"), sling_row("7", 2022, gynecology)
  ))
  testthat::expect_equal(settled$placed_by, c(
    "Not a physician", "Not a physician", "Organization", "Not a physician",
    "Organization", "Other physicians", "Listed by Medicare"
  ))
  testthat::expect_equal(settled$Rndrng_Prvdr_Type[5], undefined)
})

testthat::test_that("another physician paid as an assistant is left out", {
  settled <- settle(dplyr::bind_rows(
    sling_row("1", 2022, gynecology, fee = 600),
    sling_row("2", 2022, gynecology, fee = 640),
    sling_row("3", 2022, "General Surgery", fee = 100),
    sling_row("4", 2022, undefined, fee = 100), sling_row("4", 2021, "Urology")
  ))
  testthat::expect_equal(settled$placed_by[3], "Paid as an assistant")
  testthat::expect_true(is_nonphysician(settled$Rndrng_Prvdr_Type[3]))
  # a urologist's row follows the paper's rule, which keeps it
  testthat::expect_equal(settled$Rndrng_Prvdr_Type[4], "Urology")
})

testthat::test_that("no row is lost, added or renumbered", {
  sling_rows <- dplyr::bind_rows(
    sling_row("1", 2022, undefined, place = c("F", "O")),
    sling_row("1", 2013, "Urology"), sling_row("2", 2015, NA_character_)
  )
  settled <- settle(sling_rows)
  kept <- setdiff(names(sling_rows), "Rndrng_Prvdr_Type")
  testthat::expect_equal(settled[kept], sling_rows[kept])
  testthat::expect_equal(settled$placed_by[4], "Other physicians")
})

testthat::test_that("small groups are hidden with their slings", {
  settled <- settle(dplyr::bind_rows(
    purrr::map(as.character(1:12), \(npi) sling_row(npi, 2022, undefined)),
    sling_row("13", 2022, "General Surgery")
  ), obgyn = as.character(1:12))
  counts <- count_added_rows(settled, "first_listed_type")
  testthat::expect_equal(counts$physicians, c("12", "<11"))
  testthat::expect_equal(counts$slings, c("240", "hidden"))
})

testthat::test_that("the rows that were already right are not counted", {
  settled <- settle(dplyr::bind_rows(
    sling_row("1", 2022, gynecology),
    sling_row("2", 2022, "Nurse Practitioner")
  ))
  testthat::expect_equal(nrow(count_added_rows(settled, "first_listed_type")),
                         0)
})

# ---- The study's own code with every physician type ----
make_everyone <- function(last_other_number = 36) {
  input_folder <- tempfile("all_types")
  dir.create(input_folder)
  path_in <- function(...) file.path(input_folder, ...)
  set.seed(57288)
  people <- tibble::tibble(
    number = 1:480, npi = as.character(1000000000 + number * 2000003),
    listed = rep_len(c(gynecology, "Urology", gynecology, "Urology",
                       "Physician Assistant", "General Surgery"), 480),
    first_year = rep_len(c(2013, 2013, 2013, 2016, 2013, 2013, 2019), 480),
    last_year = rep_len(c(2023, 2023, 2017, 2023, 2020), 480),
    rural = sample(c("1", "7"), 480, TRUE, c(0.8, 0.2)),
    volume = 14 + stats::rnbinom(480, mu = 8, size = 2)
  ) |>
    # only a few other physicians, as is likely in the real files
    dplyr::filter(listed != "General Surgery" | number <= last_other_number)
  sling_rows <- tidyr::expand_grid(people, puf_year = 2013:2024) |>
    dplyr::filter(puf_year >= first_year,
                  puf_year <= last_year | puf_year == 2024 & last_year == 2023)
  went_undefined <- people$npi[people$listed != "Physician Assistant"][1:30]
  sling_rows <- dplyr::transmute(
    sling_rows, Rndrng_NPI = npi, puf_year = as.integer(puf_year),
    Rndrng_Prvdr_Type = ifelse(npi %in% went_undefined & puf_year >= 2021,
                               undefined, listed),
    Rndrng_Prvdr_Ent_Cd = "I", Rndrng_Prvdr_State_Abrvtn = "CO",
    Rndrng_Prvdr_RUCA = rural, HCPCS_Cd = "57288", Place_Of_Srvc = "F",
    Tot_Srvcs = pmax(11, volume + stats::rpois(dplyr::n(), 4) - 4),
    Tot_Benes = Tot_Srvcs, Avg_Mdcr_Alowd_Amt = 640
  )
  dir.create(path_in("work"))
  saveRDS(dplyr::filter(sling_rows, puf_year <= 2023), path_in("cache.rds"))
  saveRDS(dplyr::select(dplyr::filter(sling_rows, puf_year == 2024),
                        -"Rndrng_Prvdr_RUCA"),
          path_in("work", "puf_2024_57288.rds"))
  gynecologists <- dplyr::filter(people, listed == gynecology)
  readr::write_csv(tibble::tibble(
    npi = gynecologists$npi, subspecialty = rep_len(c(
      "Female Pelvic Medicine and Reconstructive Surgery", NA, NA, NA, "MIG"
    ), nrow(gynecologists))
  ), path_in("abog.csv"))
  readr::write_csv(tibble::tibble(
    npi = people$npi[people$listed == "Urology"][seq(1, 160, 5)]
  ), path_in("abu.csv"))
  urps_ids <- gynecologists$npi[seq(1, nrow(gynecologists), 5)]
  readr::write_csv(tibble::tibble(
    npi = urps_ids, sub1startdate = "2013-06-01",
    subspecialty = "Female Pelvic Medicine and Reconstructive Surgery"
  ), path_in("dated.csv"))
  dir.create(path_in("doctor_files"))
  readr::write_csv(tibble::tibble(
    NPI = people$npi, gndr = sample(c("M", "F"), nrow(people), TRUE),
    Grd_yr = sample(1970:1989, nrow(people), TRUE)
  ), path_in("doctor_files", "archive_2014.csv"))
  connection <- DBI::dbConnect(RSQLite::SQLite(), path_in("medicare.sqlite"))
  purrr::walk(2013:2023, function(data_year) {
    this_year <- dplyr::filter(sling_rows, puf_year == data_year)
    everyone <- dplyr::left_join(
      dplyr::transmute(people, Rndrng_NPI = npi, listed),
      dplyr::select(this_year, "Rndrng_NPI", "Rndrng_Prvdr_Type"),
      by = "Rndrng_NPI"
    )
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_", data_year), dplyr::transmute(
        everyone, Rndrng_NPI, Tot_Benes = 150,
        Rndrng_Prvdr_Type = dplyr::coalesce(Rndrng_Prvdr_Type, listed)
      )
    )
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_by_service_", data_year),
      dplyr::transmute(everyone, Rndrng_NPI, HCPCS_Cd = "52000",
                       Tot_Srvcs = 20)
    )
    DBI::dbWriteTable(
      connection, sprintf("MUP_DPR_RY25_P04_V10_DY%d_NPI", data_year - 2000),
      dplyr::transmute(everyone, PRSCRBR_NPI = Rndrng_NPI, Tot_Clms = 40)
    )
  })
  DBI::dbDisconnect(connection)
  list(
    paths = list(
      repo = study_repo, cache = path_in("cache.rds"), raw_folder = input_folder,
      abog = path_in("abog.csv"), abu = path_in("abu.csv"),
      certyear = path_in("none.csv"), work_folder = path_in("work"),
      tables_folder = path_in("tables"),
      doctor_archives = path_in("doctor_files"),
      medicare_database = path_in("medicare.sqlite")
    ),
    dated = path_in("dated.csv"), people = people, went_undefined = went_undefined,
    sling_rows = dplyr::filter(sling_rows, puf_year <= 2023)
  )
}

testthat::test_that("every physician's slings are in the new cohort", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_everyone()
  known <- count_study(build_study_rows(study$paths, FALSE))
  counted <- run_physician_types(study$paths, "count", known, NULL, FALSE)
  compared <- counted$paper_and_every_type
  value_of <- function(measure, column) {
    compared[[column]][compared$measure == measure]
  }
  physicians <- dplyr::filter(study$people, listed != "Physician Assistant")
  physician_rows <- dplyr::filter(study$sling_rows,
                                  Rndrng_NPI %in% physicians$npi)
  testthat::expect_equal(value_of("Physicians", "every_type"),
                         dplyr::n_distinct(physician_rows$Rndrng_NPI))
  testthat::expect_equal(value_of("Slings", "every_type"),
                         sum(physician_rows$Tot_Srvcs))
  testthat::expect_equal(value_of("Slings", "paper"), known$slings)
  testthat::expect_gt(value_of("Generalists observed again", "every_type"),
                      value_of("Generalists observed again", "paper"))
  # the paper's file is only read; the new one is beside it, on the computer
  new_rows <- readRDS(file.path(study$paths$work_folder, "all_physician_types",
                                "puf_merged.rds"))
  testthat::expect_equal(nrow(new_rows), nrow(study$sling_rows))
  testthat::expect_equal(readRDS(study$paths$cache), study$sling_rows)
  written <- list.files(study$paths$tables_folder, recursive = TRUE,
                        full.names = TRUE) |>
    purrr::map_chr(readr::read_file) |>
    paste(collapse = "\n")
  testthat::expect_false(any(stringr::str_detect(written, study$people$npi)))
})

testthat::test_that("the count stops if the paper's numbers don't come back", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_everyone()
  testthat::expect_error(
    run_physician_types(study$paths, "count",
                        list(physicians = 1507, slings = 139296,
                             generalists = 398, observed_again = 78),
                        NULL, FALSE),
    "already reported"
  )
})

testthat::test_that("the study reruns with every physician type", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_everyone()
  known <- count_study(build_study_rows(study$paths, FALSE))
  cms_counts <- dplyr::bind_rows(
    dplyr::count(study$sling_rows, year = puf_year, name = "cms_sling_rows"),
    tibble::tibble(year = 2024L, cms_sling_rows = nrow(readRDS(
      file.path(study$paths$work_folder, "puf_2024_57288.rds")
    )))
  )
  counted <- run_physician_types(study$paths, "count", known, NULL, FALSE)
  rerun <- run_physician_types(study$paths, "study", known, cms_counts, FALSE)
  value_of <- function(name) {
    rerun$manuscript_values$value[rerun$manuscript_values$value_name == name]
  }
  every_type <- counted$paper_and_every_type
  testthat::expect_equal(
    as.numeric(value_of("analytic_procs")),
    every_type$every_type[every_type$measure == "Slings"]
  )
  testthat::expect_true("Other/uncertain" %in%
                          rerun$annual_specialty_volume$Specialty)
  # 2024 was settled the same way
  physicians <- dplyr::filter(study$people, listed != "Physician Assistant")
  rows_2024 <- readRDS(file.path(study$paths$work_folder,
                                 "puf_2024_57288.rds")) |>
    dplyr::filter(Rndrng_NPI %in% physicians$npi)
  testthat::expect_equal(
    sum(rerun$with_2024$annual_specialty_volume$`Total slings`[
      rerun$with_2024$annual_specialty_volume$Year == 2024
    ]), sum(rows_2024$Tot_Srvcs)
  )
  # the paper's own tables are not written over
  testthat::expect_false(dir.exists(file.path(study$paths$tables_folder,
                                              "whole_study")))
})

purrr::walk(c(0, 6), function(last_other_number) {
  testthat::test_that(paste("the study runs with", last_other_number / 6,
                            "other physicians"), {
    testthat::skip_if(study_repo == "", "SLING_REPO is not set")
    study <- make_everyone(last_other_number)
    known <- count_study(build_study_rows(study$paths, FALSE))
    cms_counts <- dplyr::count(study$sling_rows, year = puf_year,
                               name = "cms_sling_rows")
    unlink(name_2024_file(study$paths))
    run_physician_types(study$paths, "count", known, NULL, FALSE)
    rerun <- suppressWarnings(
      run_physician_types(study$paths, "study", known, cms_counts, FALSE)
    )
    testthat::expect_equal(
      sum(rerun$annual_specialty_volume$Specialty == "Other/uncertain") > 0,
      last_other_number > 0
    )
  })
})

testthat::test_that("the follow-up reruns with every physician type", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_everyone()
  known <- count_study(build_study_rows(study$paths, FALSE))
  counted <- run_physician_types(study$paths, "count", known, NULL, FALSE)
  followed <- run_physician_types(study$paths, "followup", known, NULL, FALSE,
                                  study$dated)
  every_type <- counted$paper_and_every_type
  status_rows <- dplyr::filter(followed$four_groups$practice_status,
                               years_checked == "2022 to 2023",
                               practice_status == status_levels[1])
  testthat::expect_setequal(
    as.numeric(status_rows$n),
    every_type$every_type[stringr::str_detect(every_type$measure, "again")]
  )
  testthat::expect_true(nrow(followed$generalists$risk_ratios) > 0)
  testthat::expect_false(dir.exists(file.path(study$paths$tables_folder,
                                              "four_groups")))
})

testthat::test_that("the appendix checks rerun, and one that stops is named", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_everyone()
  known <- count_study(build_study_rows(study$paths, FALSE))
  previous_folder <- setwd(testthat::test_path("..", ".."))
  on.exit(setwd(previous_folder))
  run_step <- function(step) {
    run_physician_types(study$paths, step, known, NULL, FALSE, study$dated,
                        county_folder = "no such folder", n_resamples = 5)
  }
  counted <- run_step("count")
  run_step("followup")
  # there are no county files here, so only that check may stop
  testthat::expect_error(run_step("appendix"),
                         "didn't finish: county_plans$")
  original_county <- run_county_plans
  on.exit(assign("run_county_plans", original_county, envir = globalenv()),
          add = TRUE)
  assign("run_county_plans", function(...) list(...)$known_totals,
         envir = globalenv())
  environment(rerun_appendix) <- globalenv()
  finished <- rerun_appendix(study$paths, name_new_paths(study$paths),
                             study$dated, "no such folder", 5, FALSE)
  every_type <- counted$paper_and_every_type$every_type
  testthat::expect_equal(finished$county_plans, every_type[1:2])
  # the new rise is what every check explains
  testthat::expect_equal(finished$cut_off_and_sources$cut_off_rise$
                           observed_rise[1], every_type[5])
  testthat::expect_true(finished$files$silent_generalists$n_new == "0")
  testthat::expect_true(all(c("free_checks", "unequal_loss", "file_checks",
                              "certification_timing") %in%
                              list.files(name_new_paths(study$paths)$
                                           tables_folder)))
})

testthat::test_that("urogynecologists without a known type are found too", {
  connection <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(connection))
  purrr::walk(2013:2023, function(data_year) {
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_", data_year), tibble::tibble(
        Rndrng_NPI = as.character(1:6), Rndrng_Prvdr_Type = c(
          gynecology, undefined, if (data_year < 2020) "Urology" else undefined,
          undefined, "Nurse Practitioner", undefined
        )
      )
    )
  })
  found <- read_missed_active(connection, 2023, as.character(c(1:3, 5)), "4",
                              FALSE)
  # 1 is listed already, 5 isn't a physician, 6 is on no list
  testthat::expect_equal(found$physician_id, c("2", "3", "4"))
  testthat::expect_equal(found$provider_type,
                         c(gynecology, "Urology", "Urology"))
})

testthat::test_that("the silent generalists are compared without names", {
  status_of <- function(ids, silent) {
    tibble::tibble(Rndrng_NPI = ids, practice_status = ifelse(
      ids %in% silent, status_levels[4], status_levels[1]
    ))
  }
  ids <- as.character(1:30)
  same <- compare_silent(status_of(ids, 1:12), status_of(ids, 1:12))
  testthat::expect_true(same$same_people)
  testthat::expect_equal(same$n_new, "12")
  changed <- compare_silent(status_of(ids, 1:12), status_of(ids, 2:13))
  testthat::expect_false(changed$same_people)
  testthat::expect_equal(changed$paper_only, "<11")
})

testthat::test_that("a rerun needs the count first", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  study <- make_everyone()
  testthat::expect_error(
    run_physician_types(study$paths, "study", NULL, NULL, FALSE), "count step"
  )
})
