# Sling study, 2010 to 2012 (EARLIER_YEARS_PLAN.md). Written before the code.
# Every physician, name and count is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")
fixture <- function(file_name) testthat::test_path("fixtures", file_name)

# ---- Part 1: one specialty file ----
write_specialty_file <- function(file_rows, folder = tempfile("psps")) {
  dir.create(folder, showWarnings = FALSE)
  file_path <- file.path(folder, "PSPS_made_up.csv")
  readr::write_csv(file_rows, file_path, na = "")
  file_path
}
one_cell <- function(specialty, count, service_type = "2", modifier = NA,
                     second_modifier = NA, code = "57288") {
  tibble::tibble(
    HCPCS_CD = code, HCPCS_INITIAL_MODIFIER_CD = modifier,
    PROVIDER_SPEC_CD = specialty, TYPE_OF_SERVICE_CD = service_type,
    HCPCS_SECOND_MODIFIER_CD = second_modifier,
    PSPS_SUBMITTED_SERVICE_CNT = as.character(count)
  )
}

testthat::test_that("only surgeons' own sling rows are counted", {
  file_path <- write_specialty_file(dplyr::bind_rows(
    one_cell("34", 100), one_cell("16", 50), one_cell("98", 20),
    one_cell("34", NA), one_cell("16", NA), one_cell("16", NA),
    one_cell("34", 40, service_type = "8"), one_cell("34", 30, modifier = "80"),
    one_cell("16", 25, second_modifier = "AS"),
    one_cell("49", 500, service_type = "F"),
    # a facility fee billed under a surgeon's specialty is not a sling either
    one_cell("34", 70, service_type = "F"),
    one_cell("34", 999, code = "52000")
  ))
  counted <- count_specialty_year(
    read_specialty_file(file_path, 2010, verbose = FALSE)
  )
  urology <- dplyr::filter(counted, .data$specialty == "Urology")
  gynecology <- dplyr::filter(counted, .data$specialty == "OB/GYN")
  testthat::expect_equal(urology$n_shown, 100)
  testthat::expect_equal(urology$n_hidden_rows, 1)
  testthat::expect_equal(gynecology$n_shown, 70)
  testthat::expect_equal(gynecology$n_hidden_rows, 2)
})

testthat::test_that("column names may differ in case and prefix", {
  file_rows <- one_cell("34", 100)
  names(file_rows) <- tolower(stringr::str_remove(names(file_rows), "PSPS_"))
  read_rows <- read_specialty_file(write_specialty_file(file_rows), 2021,
                                   verbose = FALSE)
  testthat::expect_equal(read_rows$n_services, 100)
})

testthat::test_that("a specialty code that lost its zero is still read", {
  read_rows <- read_specialty_file(write_specialty_file(dplyr::bind_rows(
    one_cell("34", "1,250"), one_cell("8", "*")
  )), 2012, verbose = FALSE)
  testthat::expect_equal(read_rows$PROVIDER_SPEC_CD, c("34", "08"))
  testthat::expect_equal(read_rows$n_services, c(1250, NA))
})

testthat::test_that("Hall of Shame: the restricted file is refused", {
  testthat::expect_error(
    read_specialty_file(fixture("restricted_specialty_file_hall_of_shame.csv"),
                        2010, verbose = FALSE), "restricted"
  )
})

testthat::test_that("a file without slings or without a column stops", {
  testthat::expect_error(read_specialty_file(write_specialty_file(
    one_cell("34", 100, code = "52000")
  ), 2010, verbose = FALSE), "no sling rows")
  testthat::expect_error(read_specialty_file(write_specialty_file(
    dplyr::select(one_cell("34", 100), -"TYPE_OF_SERVICE_CD")
  ), 2010, verbose = FALSE), "TYPE_OF_SERVICE_CD")
  testthat::expect_error(read_specialty_file(write_specialty_file(
    one_cell("34", "many")
  ), 2010, verbose = FALSE), "not a number")
})

# ---- Part 1: the proportion and its reading ----
make_counts <- function(urology_shown, hidden_rows = 0) {
  dplyr::bind_rows(
    tibble::tibble(year = 2010:2015, specialty = "Urology",
                   n_shown = urology_shown, n_hidden_rows = hidden_rows),
    tibble::tibble(year = 2010:2015, specialty = "OB/GYN",
                   n_shown = 10000 - urology_shown, n_hidden_rows = hidden_rows)
  )
}

testthat::test_that("hidden rows count as 1, 5 or 10, with exact limits", {
  shares <- calculate_urology_share(make_counts(rep(6000, 6), 100))
  first_year <- dplyr::filter(shares, .data$year == 2010)
  testthat::expect_equal(first_year$hidden_as, c(1, 5, 10))
  testthat::expect_equal(first_year$urology_pct,
                         100 * c(6100 / 10200, 6500 / 11000, 7000 / 12000))
  testthat::expect_equal(first_year$lowest_pct, rep(100 * 6100 / 11100, 3))
  testthat::expect_equal(first_year$highest_pct, rep(100 * 7000 / 11100, 3))
  # property: every version lies inside the limits
  testthat::expect_true(all(shares$urology_pct >= shares$lowest_pct &
                              shares$urology_pct <= shares$highest_pct))
})

testthat::test_that("the reading follows the plan's table", {
  read_of <- function(urology_shown, hidden_rows = 0, blanks = TRUE) {
    read_specialty_trend(calculate_urology_share(
      make_counts(urology_shown, hidden_rows)
    ), blanks)$reading[1]
  }
  # falls 2 points a year before and after
  testthat::expect_match(read_of(6000 - 200 * (0:5)), "already under way")
  # exactly half as fast before
  testthat::expect_match(read_of(c(6000, 5900, 5800, 5600, 5400, 5200)),
                         "already under way")
  # flat, then falls
  testthat::expect_match(read_of(c(6000, 6000, 6000, 5700, 5400, 5100)),
                         "mainly after 2012")
  # a rise before is also "mainly after"
  testthat::expect_match(read_of(c(5800, 5900, 6000, 5700, 5400, 5100)),
                         "mainly after 2012")
  # a third as fast
  testthat::expect_match(read_of(c(6000, 5900, 5800, 5500, 5200, 4900)),
                         "can't tell")
  # nothing happens after 2012
  testthat::expect_match(read_of(c(6000, 5800, 5600, 5600, 5600, 5600)),
                         "can't tell")
  # small rows left out rather than blank
  testthat::expect_match(read_of(6000 - 200 * (0:5), 0, FALSE), "can't tell")
})

testthat::test_that("a missing year stops the comparison", {
  shares <- calculate_urology_share(make_counts(rep(6000, 6)))
  testthat::expect_error(read_specialty_trend(
    dplyr::filter(shares, .data$year != 2012), TRUE
  ), "2012")
})

testthat::test_that("Hall of Shame: a cut-off specialty file is caught", {
  sling_cells <- tibble::tibble(
    year = 2013L, PROVIDER_SPEC_CD = c("34", "16", "49"),
    n_services = c(9000, 9000, NA)
  )
  national <- tibble::tibble(year = 2013, national_services = 37248)
  testthat::expect_error(
    check_specialty_totals(sling_cells, national, FALSE), "2013"
  )
  sling_cells$n_services <- c(15000, 15000, 9000)
  checked <- check_specialty_totals(sling_cells, national, FALSE)
  testthat::expect_equal(checked$highest_possible, 39000)
})

# ---- Part 2: the 2012 surgeon file ----
testthat::test_that("Hall of Shame: old names become the later ones", {
  sling_rows <- read_old_surgeon_file(
    fixture("old_specialty_names_hall_of_shame.txt"), 2012, 0, FALSE
  )
  testthat::expect_equal(nrow(sling_rows), 3)
  testthat::expect_equal(sling_rows$Rndrng_Prvdr_Type, c(
    "Obstetrics & Gynecology", "Gynecological Oncology", "Urology"
  ))
  testthat::expect_true(all(puf_columns %in% names(sling_rows)))
  testthat::expect_equal(sling_rows$Tot_Srvcs, c(20, 12, 15))
  testthat::expect_type(sling_rows$puf_year, "integer")
})

testthat::test_that("a short 2012 file, a small count and a repeat stop", {
  old_path <- fixture("old_specialty_names_hall_of_shame.txt")
  testthat::expect_error(read_old_surgeon_file(old_path, 2012, 9e6, FALSE),
                         "9 million")
  file_lines <- readLines(old_path)
  write_lines <- function(new_lines) {
    new_path <- tempfile(fileext = ".txt")
    writeLines(new_lines, new_path)
    new_path
  }
  testthat::expect_error(read_old_surgeon_file(write_lines(
    stringr::str_replace(file_lines, "\t15\t14\t", "\t15\t9\t")
  ), 2012, 0, FALSE), "under 11")
  testthat::expect_error(read_old_surgeon_file(
    write_lines(c(file_lines, file_lines[3])), 2012, 0, FALSE
  ), "duplicate")
})

testthat::test_that("Hall of Shame: a stray quote doesn't swallow rows", {
  file_lines <- readLines(fixture("old_specialty_names_hall_of_shame.txt"))
  file_lines[3] <- stringr::str_replace(file_lines[3], "MADE UP", "\"MADE UP")
  quoted_path <- tempfile(fileext = ".txt")
  writeLines(file_lines, quoted_path)
  testthat::expect_equal(
    nrow(read_old_surgeon_file(quoted_path, 2012, 0, FALSE)), 3
  )
})

testthat::test_that("the change from 2012 to 2013 is read as planned", {
  make_people <- function(certified_2012, certified_2013) {
    tidyr::expand_grid(position = 1:400, puf_year = 2012:2013) |>
      dplyr::mutate(
        Rndrng_NPI = as.character(1e9 + .data$position),
        is_urps = .data$position <= 200,
        n_services = dplyr::case_when(
          !.data$is_urps ~ 20, .data$puf_year == 2012 ~ certified_2012,
          TRUE ~ certified_2013
        ),
        specialty_group = ifelse(.data$is_urps, "URPS (OB/GYN)", "Urology")
      )
  }
  read_change <- function(...) {
    compare_early_change(make_people(...), 2012, 2013, 200, 57288, FALSE)
  }
  testthat::expect_match(read_change(20, 40)$reading, "already rising")
  testthat::expect_match(read_change(40, 20)$reading, "not rising")
  steady <- read_change(20, 20)
  testthat::expect_match(steady$reading, "can't tell")
  testthat::expect_equal(steady$points, 0)
  testthat::expect_equal(read_change(20, 40)$points, 100 * (2 / 3 - 1 / 2))
  # the same seed gives the same interval
  testthat::expect_equal(read_change(20, 40), read_change(20, 40))
})

testthat::test_that("physician counts under 11 are hidden", {
  few_rows <- tibble::tibble(
    Rndrng_NPI = as.character(1:30), puf_year = 2012L, n_services = 20,
    specialty_group = c(rep("URPS (OB/GYN)", 15), rep("Urology", 5),
                        rep("General OB/GYN", 10))
  )
  yearly <- summarise_early_groups(few_rows)
  testthat::expect_equal(
    yearly$n_physicians[yearly$surgeon_group == "General urologists"],
    NA_real_
  )
  testthat::expect_equal(sum(yearly$pct_of_services), 100)
})

# ---- From files to tables ----
make_study_files <- function(with_2012 = TRUE) {
  folder <- tempfile("earlier")
  dir.create(folder)
  path_in <- function(...) file.path(folder, ...)
  set.seed(57288)
  people <- tibble::tibble(
    position = 1:240, Rndrng_NPI = as.character(1000000000 + .data$position),
    is_obgyn = .data$position %% 2 == 1, is_certified = .data$position <= 120
  )
  all_rows <- tidyr::expand_grid(people, puf_year = 2012:2023) |>
    dplyr::mutate(n_seen = stats::rpois(
      dplyr::n(), ifelse(.data$is_certified, 24, 15)
    )) |>
    dplyr::filter(.data$n_seen >= 11) |>
    dplyr::transmute(
      .data$Rndrng_NPI,
      Rndrng_Prvdr_Type = ifelse(.data$is_obgyn, "Obstetrics & Gynecology",
                                 "Urology"),
      Rndrng_Prvdr_Ent_Cd = "I", Rndrng_Prvdr_State_Abrvtn = "CO",
      HCPCS_Cd = "57288", Place_Of_Srvc = "F", Tot_Benes = .data$n_seen,
      Tot_Srvcs = .data$n_seen + 1, Avg_Mdcr_Alowd_Amt = 640, .data$puf_year
    )
  later_rows <- dplyr::filter(all_rows, .data$puf_year >= 2013)
  saveRDS(later_rows, path_in("puf_merged.rds"))
  certified_ids <- function(wants_obgyn) {
    people$Rndrng_NPI[people$is_certified & people$is_obgyn == wants_obgyn]
  }
  readr::write_csv(tibble::tibble(
    npi = certified_ids(TRUE),
    subspecialty = "Female Pelvic Medicine and Reconstructive Surgery"
  ), path_in("abog.csv"))
  readr::write_csv(tibble::tibble(npi = certified_ids(FALSE)),
                   path_in("abu.csv"))
  raw_folder <- path_in("raw")
  dir.create(raw_folder)
  if (with_2012) {
    dplyr::filter(all_rows, .data$puf_year == 2012) |>
      dplyr::transmute(
        npi = .data$Rndrng_NPI, nppes_entity_code = "I",
        nppes_provider_state = "CO",
        provider_type = stringr::str_replace(.data$Rndrng_Prvdr_Type, " & ",
                                             "/"),
        place_of_service = "F", hcpcs_code = "57288",
        line_srvc_cnt = .data$Tot_Srvcs, bene_unique_cnt = .data$Tot_Benes,
        average_Medicare_allowed_amt = 640
      ) |>
      readr::write_tsv(file.path(
        raw_folder, "Medicare_Provider_Util_Payment_PUF_CY2012.txt"
      ))
  }
  purrr::walk(2010:2023, function(year) {
    readr::write_csv(dplyr::bind_rows(
      one_cell("34", 15000 - 500 * (year - 2010)), one_cell("16", 15000),
      one_cell("34", NA), one_cell("49", 9000, service_type = "F")
    ), file.path(raw_folder, paste0("PSPS_", year, "_SUPPRESS.csv")), na = "")
  })
  national <- tibble::tibble(year = 2013:2023, national_services = 20000)
  readr::write_csv(national, path_in("national.csv"))
  list(
    paths = list(
      repo = study_repo, cache = path_in("puf_merged.rds"),
      abog = path_in("abog.csv"), abu = path_in("abu.csv"),
      raw_folder = raw_folder, work_folder = path_in("work"),
      medicare_database = path_in("no_database.duckdb"),
      tables_folder = path_in("tables")
    ),
    national_path = path_in("national.csv"),
    totals = c(dplyr::n_distinct(later_rows$Rndrng_NPI),
               sum(later_rows$Tot_Srvcs))
  )
}
run_made_up <- function(fake, step, totals = fake$totals) {
  run_earlier_years(
    input_paths = fake$paths, step = step,
    specialty_files = tibble::tibble(year = 2010:2023, url = NA_character_),
    ascertainment_path = fake$national_path, known_totals = totals,
    least_2012_rows = 0, n_resamples = 50, seed = 57288, verbose = FALSE
  )
}

testthat::test_that("check, trial and full run from files to tables", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- make_study_files()
  run_made_up(fake, "check")
  # the check shows no result
  testthat::expect_false(dir.exists(fake$paths$tables_folder))
  run_made_up(fake, "trial")
  written <- run_made_up(fake, "full")
  full_folder <- file.path(fake$paths$tables_folder, "earlier_years")
  testthat::expect_setequal(
    list.files(full_folder, pattern = "csv$"), paste0(names(written), ".csv")
  )
  testthat::expect_match(written$specialty_reading$reading[1],
                         "already under way")
  testthat::expect_setequal(written$surgeon_groups$year, 2012:2023)
  testthat::expect_equal(written$surgeon_trend$first_year, c(2013, 2012))
  all_text <- unlist(purrr::map(
    list.files(full_folder, "csv$", full.names = TRUE), readLines
  ))
  testthat::expect_false(any(stringr::str_detect(all_text, "\\b1\\d{9}\\b")))
})

testthat::test_that("Hall of Shame: 2012 may not change the paper's totals", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- make_study_files()
  testthat::expect_error(run_made_up(fake, "full", c(1507, 139296)),
                         "already reported")
  testthat::expect_false(dir.exists(fake$paths$tables_folder))
})

testthat::test_that("without the 2012 file, part 1 is still done", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- make_study_files(with_2012 = FALSE)
  written <- run_made_up(fake, "full")
  testthat::expect_true("specialty_reading" %in% names(written))
  testthat::expect_false("surgeon_change" %in% names(written))
})

# ---- Downloads: one file at a time ----
make_download <- function(years = 2010) {
  source_paths <- purrr::map_chr(years, function(year) {
    write_specialty_file(dplyr::bind_rows(one_cell("34", 100 + year),
                                          one_cell("16", NA)))
  })
  folder <- tempfile("download")
  list(
    files = tibble::tibble(year = years, url = paste0("file://", source_paths)),
    sources = source_paths, raw_folder = file.path(folder, "raw"),
    paths = list(raw_folder = file.path(folder, "raw"),
                 work_folder = file.path(folder, "work"))
  )
}
true_size <- function(url) file.size(stringr::str_remove(url, "^file://"))
plenty <- function(folder) 1e12
fetch <- function(made, size_reader = true_size, space_reader = plenty) {
  download_specialty_slings(made$files, made$paths, size_reader, space_reader,
                            20e9, FALSE)
}

testthat::test_that("the slings are kept and the big download is removed", {
  made <- make_download(2010:2012)
  fetch(made)
  testthat::expect_length(list.files(made$raw_folder), 0)
  gathered <- gather_specialty_cells(made$paths, 2010:2012, FALSE)
  testthat::expect_equal(gathered$n_services[gathered$PROVIDER_SPEC_CD == "34"],
                         c(2110, 2111, 2112))
  # a second run fetches nothing again
  file.remove(made$sources)
  testthat::expect_no_error(fetch(made))
})

testthat::test_that("Hall of Shame: a file that was already there stays", {
  made <- make_download()
  dir.create(made$raw_folder, recursive = TRUE)
  own_copy <- file.path(made$raw_folder, "PSPS_2010_SUPPRESS.csv")
  file.copy(made$sources, own_copy)
  other_file <- file.path(made$raw_folder, "something_else.csv")
  writeLines("keep me", other_file)
  file.remove(made$sources)
  fetch(made)
  testthat::expect_true(file.exists(own_copy))
  testthat::expect_true(file.exists(other_file))
  testthat::expect_equal(
    nrow(gather_specialty_cells(made$paths, 2010, FALSE)), 2
  )
})

testthat::test_that("a broken download is removed and nothing is kept", {
  made <- make_download()
  testthat::expect_error(fetch(made, \(url) true_size(url) + 1), "not whole")
  testthat::expect_length(list.files(made$raw_folder), 0)
  testthat::expect_error(gather_specialty_cells(made$paths, 2010, FALSE),
                         "2010")
})

testthat::test_that("Hall of Shame: a nearly full drive stops it first", {
  made <- make_download()
  file_size <- true_size(made$files$url)
  testthat::expect_error(fetch(made, space_reader = \(folder) 20e9), "room")
  testthat::expect_length(list.files(made$raw_folder), 0)
  # exactly enough is enough
  testthat::expect_no_error(
    fetch(made, space_reader = \(folder) 20e9 + file_size)
  )
  # without a size from the server there must be 10 GB on top of the limit
  unsized <- make_download()
  testthat::expect_error(fetch(unsized, \(url) NA_real_, \(folder) 29e9),
                         "room")
  testthat::expect_no_error(fetch(unsized, \(url) NA_real_,
                                  \(folder) 31e9))
})

testthat::test_that("Hall of Shame: the server's size line is read", {
  # the hyphen in Content-Length was once taken for a minus sign
  testthat::expect_equal(read_size_line(c(
    "HTTP/1.1 302 Found\r\n", "Content-Length: 0\r\n",
    "HTTP/1.1 200 OK\r\n", "Content-Length: 32000154\r\n"
  )), 32000154)
  testthat::expect_equal(read_size_line("content-length: 15\r\n"), 15)
  testthat::expect_equal(read_size_line("HTTP/2 200\r\n"), NA_real_)
})

testthat::test_that("free space is read from the drive", {
  testthat::expect_gt(ask_free_space(tempdir()), 1e6)
})

testthat::test_that("2012 can come from the Medicare database instead", {
  testthat::skip_if_not_installed("RSQLite")
  database_path <- tempfile(fileext = ".sqlite")
  connection <- DBI::dbConnect(RSQLite::SQLite(), database_path)
  DBI::dbWriteTable(connection, "medicare_part_b_by_service_2012", tibble::tibble(
    Rndrng_NPI = c("1000000001", "1000000002"), Rndrng_Prvdr_Ent_Cd = "I",
    Rndrng_Prvdr_Type = "Obstetrics/Gynecology",
    Rndrng_Prvdr_State_Abrvtn = "CO", HCPCS_Cd = c("57288", "52000"),
    Place_Of_Srvc = "F", Tot_Benes = 12, Tot_Srvcs = 13,
    Avg_Mdcr_Alowd_Amt = 640
  ))
  DBI::dbDisconnect(connection)
  paths <- list(raw_folder = tempdir(), medicare_database = database_path)
  found_rows <- load_old_surgeon_rows(paths, 0, FALSE)
  testthat::expect_equal(found_rows$Rndrng_Prvdr_Type,
                         "Obstetrics & Gynecology")
  testthat::expect_error(load_old_surgeon_rows(paths, 9e6, FALSE), "9 million")
})
