# Written before the code. All rows are made up.
root <- testthat::test_path("..", "..")
purrr::walk(list.files(file.path(root, "R"), pattern = "\\.R$",
                       full.names = TRUE), source)

make_visits <- function(n, quarter, code, sex = "F", age = "14", payer = "BL",
                        procedure = "57288", other_procedure = "") {
  tibble::tibble(
    SERVICE_QUARTER = rep(quarter, n), RECORD_ID = NA_character_,
    SEX_CODE = sex, PAT_AGE = age, FIRST_PAYMENT_SRC = payer,
    PROC_CODE_1 = other_procedure, PROC_CODE_2 = procedure,
    surgeon = code
  )
}

write_visits <- function(visits, file_path, surgeon_column) {
  visits |>
    dplyr::mutate(RECORD_ID = sprintf("%012d", dplyr::row_number())) |>
    dplyr::rename(!!surgeon_column := "surgeon") |>
    readr::write_tsv(file_path, na = "")
  file_path
}

testthat::test_that("both names of the surgeon column are read", {
  folder <- withr::local_tempdir()
  visits <- make_visits(3, "2013Q1", "0000000007")
  old_file <- write_visits(visits, file.path(folder, "a.txt"),
                           "PHYSICIAN_1_UNIF_ID")
  new_file <- write_visits(visits, file.path(folder, "b.txt"),
                           "PHYSICIAN1_INDEX_NUMBER")
  old_read <- read_texas_quarter(old_file, least_visits = 1, verbose = FALSE)
  new_read <- read_texas_quarter(new_file, least_visits = 1, verbose = FALSE)
  testthat::expect_equal(old_read, new_read)
  testthat::expect_equal(sum(old_read$sling_cells$n_slings), 3)
})

testthat::test_that("Hall of Shame: codes keep their leading zeros", {
  # read as a number, 0000000007 and 7 would merge
  folder <- withr::local_tempdir()
  visits <- dplyr::bind_rows(make_visits(2, "2013Q1", "0000000007"),
                             make_visits(1, "2013Q1", "7"))
  one_file <- write_visits(visits, file.path(folder, "a.txt"),
                           "PHYSICIAN_1_UNIF_ID")
  one_read <- read_texas_quarter(one_file, least_visits = 1, verbose = FALSE)
  testthat::expect_equal(dplyr::n_distinct(one_read$surgeon_rows$surgeon_code),
                         2)
})

testthat::test_that("hidden, unmatched and blank codes are not surgeons", {
  folder <- withr::local_tempdir()
  visits <- dplyr::bind_rows(
    make_visits(4, "2013Q1", "9999999998"), make_visits(3, "2013Q1",
                                                        "9999999999"),
    make_visits(2, "2013Q1", ""), make_visits(1, "2013Q1", "0000000001")
  )
  one_file <- write_visits(visits, file.path(folder, "a.txt"),
                           "PHYSICIAN_1_UNIF_ID")
  one_read <- read_texas_quarter(one_file, least_visits = 1, verbose = FALSE)
  shown <- one_read$sling_cells |>
    dplyr::summarise(n = sum(.data$n_slings), .by = "code_status")
  testthat::expect_equal(shown$n[shown$code_status == "hidden"], 4)
  testthat::expect_equal(shown$n[shown$code_status == "no code"], 5)
  testthat::expect_equal(shown$n[shown$code_status == "shown"], 1)
  testthat::expect_equal(one_read$surgeon_rows$surgeon_code, "0000000001")
})

testthat::test_that("men, other codes and age bands are handled", {
  folder <- withr::local_tempdir()
  visits <- dplyr::bind_rows(
    make_visits(5, "2013Q1", "0000000001", sex = "M"),
    make_visits(2, "2013Q1", "0000000001", procedure = "57287"),
    make_visits(1, "2013Q1", "0000000001", age = "15"),
    make_visits(1, "2013Q1", "0000000001", age = "16", payer = "MB"),
    make_visits(1, "2013Q1", "0000000001", age = "24", payer = "16"),
    make_visits(1, "2013Q1", "0000000001", age = "`")
  )
  one_file <- write_visits(visits, file.path(folder, "a.txt"),
                           "PHYSICIAN_1_UNIF_ID")
  cells <- read_texas_quarter(one_file, 1, verbose = FALSE)$sling_cells
  by_age <- dplyr::summarise(cells, n = sum(.data$n_slings), .by = "age_band")
  testthat::expect_equal(sum(by_age$n), 4)
  testthat::expect_equal(by_age$n[by_age$age_band == "Under 65"], 2)
  testthat::expect_equal(by_age$n[by_age$age_band == "65 or older"], 1)
  # Medicare HMO (16) is not traditional Medicare
  testthat::expect_equal(sum(cells$n_slings[cells$is_medicare]), 1)
})

testthat::test_that("reading in pieces changes nothing", {
  folder <- withr::local_tempdir()
  visits <- make_visits(50, "2013Q1", rep(c("0000000001", "0000000002"), 25))
  one_file <- write_visits(visits, file.path(folder, "a.txt"),
                           "PHYSICIAN_1_UNIF_ID")
  testthat::expect_equal(
    read_texas_quarter(one_file, 1, chunk_rows = 7, verbose = FALSE),
    read_texas_quarter(one_file, 1, chunk_rows = 1000, verbose = FALSE)
  )
})

testthat::test_that("bad files stop the run", {
  folder <- withr::local_tempdir()
  visits <- make_visits(3, "2013Q1", "0000000001")
  no_surgeon <- write_visits(visits, file.path(folder, "a.txt"), "SOMETHING")
  testthat::expect_error(read_texas_quarter(no_surgeon, 1, verbose = FALSE),
                         "surgeon")
  short_file <- write_visits(visits, file.path(folder, "b.txt"),
                             "PHYSICIAN_1_UNIF_ID")
  testthat::expect_error(read_texas_quarter(short_file, verbose = FALSE),
                         "cut-off download")
  testthat::expect_error(
    combine_texas_quarters(list(
      read_texas_quarter(short_file, 1, verbose = FALSE),
      read_texas_quarter(short_file, 1, verbose = FALSE)
    )), "twice"
  )
})

testthat::test_that("a late visit counts in the year of its service", {
  folder <- withr::local_tempdir()
  first_file <- write_visits(make_visits(5, "2013Q4", "0000000001"),
                             file.path(folder, "a.txt"), "PHYSICIAN_1_UNIF_ID")
  second_file <- write_visits(
    dplyr::bind_rows(make_visits(6, "2014Q1", "0000000001"),
                     make_visits(1, "2013Q4", "0000000001")),
    file.path(folder, "b.txt"), "PHYSICIAN_1_UNIF_ID"
  )
  both <- combine_texas_quarters(purrr::map(
    c(first_file, second_file), read_texas_quarter, least_visits = 1,
    verbose = FALSE
  ))
  by_year <- dplyr::summarise(both$sling_cells, n = sum(.data$n_slings),
                              .by = "service_year")
  testthat::expect_equal(by_year$n[by_year$service_year == 2013], 6)
})

# made-up study data for the questions ----------------------------------------
make_cells <- function(surgeon_code, service_year, n_slings,
                       age_band = "Under 65", is_medicare = FALSE,
                       code_status = "shown") {
  tibble::tibble(surgeon_code, service_year, n_slings, age_band, is_medicare,
                 code_status)
}
make_rows <- function(surgeon_code, service_year, n_visits = 100, n_men = 0,
                      n_uterine = 5) {
  tidyr::expand_grid(surgeon_code, service_year) |>
    dplyr::mutate(n_visits = n_visits, n_men = n_men,
                  n_women = .data$n_visits - .data$n_men,
                  n_uterine = n_uterine)
}

testthat::test_that("gate 1 needs 60% in every year", {
  cells <- dplyr::bind_rows(
    make_cells("a", 2010, 61), make_cells(NA, 2010, 39, code_status = "hidden"),
    make_cells("a", 2011, 59), make_cells(NA, 2011, 41, code_status = "hidden")
  )
  gate <- check_texas_coverage(cells, 2010:2011)
  testthat::expect_equal(gate$by_year$pct_shown, c(61, 59))
  testthat::expect_false(gate$passed)
  testthat::expect_true(check_texas_coverage(cells, 2010)$passed)
  # a year with no slings at all can't pass
  testthat::expect_false(check_texas_coverage(cells, 2010:2012)$passed)
})

testthat::test_that("gate 2 finds a year when the codes were reissued", {
  steady <- make_rows(sprintf("s%02d", 1:20), 2010:2013)
  testthat::expect_true(check_texas_codes(steady, 2010:2013)$passed)
  reissued <- dplyr::bind_rows(
    make_rows(sprintf("s%02d", 1:20), 2010:2011),
    make_rows(sprintf("t%02d", 1:20), 2012:2013)
  )
  gate <- check_texas_codes(reissued, 2010:2013)
  testthat::expect_false(gate$passed)
  testthat::expect_equal(gate$by_pair$pct_kept, c(100, 0, 100))
})

testthat::test_that("question 1 places each early surgeon once", {
  cells <- dplyr::bind_rows(
    make_cells(c("stays", "fewer", "none", "gone"), 2010, 12),
    make_cells("never", 2010, 10),
    make_cells("stays", 2016, 5), make_cells("stays", 2017, 11),
    make_cells("fewer", 2017, 3)
  )
  rows <- make_rows(c("stays", "fewer", "none"), 2010:2017)
  followed <- follow_texas_surgeons(cells, rows)
  testthat::expect_equal(sum(followed$counts$n_surgeons), 4)
  testthat::expect_equal(followed$counts$n_surgeons, c(1, 1, 1, 1))
  testthat::expect_equal(followed$main_number$pct_still_some, 100 / 3)
})

testthat::test_that("question 1 is read by the written rule", {
  testthat::expect_match(read_texas_follow(55, 70, 90), "overstate")
  testthat::expect_match(read_texas_follow(5, 20, 90), "stopping")
  testthat::expect_match(read_texas_follow(5, 20, 79), "settle")
  testthat::expect_match(read_texas_follow(20, 60, 90), "settle")
  testthat::expect_match(read_texas_follow(50, 70, 90), "settle")
})

testthat::test_that("question 2 adds up and copies Medicare's line", {
  cells <- dplyr::bind_rows(
    make_cells("a", 2010, 6), make_cells("a", 2010, 6, "65 or older", TRUE),
    make_cells("b", 2010, 30), make_cells("c", 2010, 2, "65 or older", TRUE)
  )
  volume <- summarise_texas_volume(cells)
  every_payer <- dplyr::filter(volume, .data$patients == "All patients")
  testthat::expect_equal(sum(every_payer$pct_slings), 100)
  testthat::expect_equal(every_payer$n_surgeons, c(1, 1, 1))
  medicare <- dplyr::filter(volume,
                            .data$patients == "Traditional Medicare only")
  testthat::expect_equal(medicare$n_surgeons[medicare$volume == "1 to 10"], 2)
})

testthat::test_that("types follow the written rule at its edges", {
  rows <- dplyr::bind_rows(
    make_rows("uro", 2010, n_men = 20), make_rows("nearly", 2010, n_men = 19),
    make_rows("gyn", 2010, n_men = 1), make_rows("two_pct", 2010, n_men = 2),
    make_rows("no_uterus", 2010, n_uterine = 0),
    make_rows("few", 2010, n_visits = 19, n_men = 19)
  )
  types <- classify_texas_surgeons(rows) |>
    dplyr::pull("practice_type", name = "surgeon_code")
  testthat::expect_equal(unname(types[c("uro", "gyn")]),
                         c("Urologist-like", "Gynecologist-like"))
  testthat::expect_true(all(
    types[c("nearly", "two_pct", "no_uterus", "few")] == "Unclear"))
})

testthat::test_that("question 3 finds a planted shift, and no false one", {
  codes <- sprintf("s%03d", 1:100)
  types <- tibble::tibble(
    surgeon_code = codes,
    practice_type = rep(c("Urologist-like", "Gynecologist-like"), each = 50)
  )
  planted <- dplyr::bind_rows(
    make_cells(codes, 2010, 10),
    make_cells(codes, 2017, rep(c(4, 16), each = 50))
  )
  shift <- estimate_texas_shift(planted, types, n_resamples = 100, seed = 1)
  whole <- dplyr::filter(shift, .data$age_band == "All ages")
  testthat::expect_equal(whole$change, -30)
  testthat::expect_lt(whole$upper, 0)
  testthat::expect_match(whole$reading, "moved away")
  level <- dplyr::bind_rows(make_cells(codes, 2010, 10),
                            make_cells(codes, 2017, 10))
  still <- estimate_texas_shift(level, types, n_resamples = 100, seed = 1)
  testthat::expect_match(still$reading[1], "settle")
})

testthat::test_that("question 3: unclear surgeons can overturn a fall", {
  types <- tibble::tibble(
    surgeon_code = c("u", "g", "x"),
    practice_type = c("Urologist-like", "Gynecologist-like", "Unclear")
  )
  cells <- dplyr::bind_rows(
    make_cells(c("u", "g", "x"), 2010, c(50, 50, 0)),
    make_cells(c("u", "g", "x"), 2017, c(40, 60, 500))
  )
  shift <- estimate_texas_shift(cells, types, n_resamples = 20, seed = 1)
  testthat::expect_gt(shift$change_if_unclear_urologist[1], 0)
  testthat::expect_match(shift$reading[1], "settle")
})

testthat::test_that("the same seed gives the same interval", {
  codes <- sprintf("s%02d", 1:30)
  types <- tibble::tibble(surgeon_code = codes, practice_type = rep(
    c("Urologist-like", "Gynecologist-like"), 15))
  cells <- dplyr::bind_rows(make_cells(codes, 2010, 1:30),
                            make_cells(codes, 2017, 30:1))
  testthat::expect_equal(estimate_texas_shift(cells, types, 50, 7),
                         estimate_texas_shift(cells, types, 50, 7))
})

testthat::test_that("the whole run: check, trial, full, and what it saves", {
  texas_folder <- withr::local_tempdir()
  tables_folder <- withr::local_tempdir()
  work_folder <- withr::local_tempdir()
  set.seed(3)
  codes <- sprintf("%010d", 1:60)
  purrr::walk(2010:2017, function(data_year) {
    purrr::walk(1:4, function(quarter) {
      label <- paste0(data_year, "Q", quarter)
      visits <- dplyr::bind_rows(
        make_visits(240, label, rep(codes, 4),
                    age = sample(c("14", "17"), 240, TRUE)),
        make_visits(600, label, rep(codes, 10), procedure = "",
                    sex = rep(rep(c("M", "F"), each = 30), 10),
                    other_procedure = "58558"),
        make_visits(20, label, "9999999998")
      )
      write_visits(visits, file.path(texas_folder, paste0(label, "_base.txt")),
                   if (data_year < 2015) "PHYSICIAN_1_UNIF_ID" else
                     "PHYSICIAN1_INDEX_NUMBER")
    })
  })
  settings <- list(texas_folder = texas_folder, tables_folder = tables_folder,
                   work_folder = work_folder, least_visits = 100,
                   n_resamples = 20, seed = 1, verbose = FALSE)
  run_step <- function(step) do.call(run_texas_check, c(list(step = step),
                                                        settings))
  testthat::expect_null(run_step("check"))
  testthat::expect_length(list.files(tables_folder, recursive = TRUE), 0)
  trial <- run_step("trial")
  testthat::expect_named(trial, "coverage")
  full <- run_step("full")
  testthat::expect_true(all(c("coverage", "code_gate", "follow", "volume",
                              "shift") %in% names(full)))
  saved_files <- list.files(tables_folder, "csv$", recursive = TRUE,
                            full.names = TRUE)
  testthat::expect_gt(length(saved_files), 4)
  saved_text <- purrr::map(saved_files, readr::read_lines) |> unlist()
  # no surgeon's code may leave the Mac
  testthat::expect_false(any(stringr::str_detect(saved_text, "\\d{10}")))
  # counts from 1 to 10 are hidden
  saved_counts <- purrr::map(saved_files, function(one_file) {
    readr::read_csv(one_file, show_col_types = FALSE) |>
      dplyr::select(dplyr::starts_with("n_")) |>
      unlist()
  }) |> unlist()
  testthat::expect_false(any(saved_counts %in% 1:10))
  # the state's files are never touched
  testthat::expect_length(list.files(texas_folder), 32)
})

testthat::test_that("a zipped quarter is read, and only the copy is removed", {
  testthat::skip_if(Sys.which("zip") == "")
  texas_folder <- withr::local_tempdir()
  work_folder <- withr::local_tempdir()
  text_file <- write_visits(make_visits(200, "2013Q1", "0000000001"),
                            file.path(texas_folder, "PUDF_base1q2013_tab.txt"),
                            "PHYSICIAN_1_UNIF_ID")
  zip_path <- file.path(texas_folder, "op_1q2013_tab.zip")
  utils::zip(zip_path, text_file, flags = "-jq")
  file.remove(text_file)
  one_read <- summarise_texas_file(zip_path, work_folder, 100, FALSE)
  testthat::expect_equal(sum(one_read$sling_cells$n_slings), 200)
  testthat::expect_true(file.exists(zip_path))
  testthat::expect_length(list.files(work_folder, "txt$", recursive = TRUE), 0)
  # the second time it comes from the saved summary
  testthat::expect_equal(summarise_texas_file(zip_path, work_folder, 100,
                                              FALSE), one_read)
})

testthat::test_that("Hall of Shame: a hidden count can't be subtracted out", {
  volume <- tibble::tibble(
    patients = "All patients", service_year = rep(2010:2012, each = 3),
    volume = rep(c("1 to 10", "11 to 24", "25 or more"), 3),
    n_surgeons = c(5, 40, 30, 20, 40, 30, 5, 6, 30), n_slings = 100,
    pct_slings = 33
  )
  safe <- hide_small_groups(volume, "n_surgeons", c("patients", "service_year"))
  # one small count: the next smallest is hidden too
  testthat::expect_equal(is.na(safe$n_surgeons),
                         c(TRUE, FALSE, TRUE, FALSE, FALSE, FALSE,
                           TRUE, TRUE, FALSE))
  testthat::expect_equal(is.na(safe$pct_slings), is.na(safe$n_surgeons))
  # ties hide a second count as well
  tied <- hide_small_groups(tibble::tibble(n_surgeons = c(5, 20, 20)),
                            "n_surgeons", character())
  testthat::expect_gte(sum(is.na(tied$n_surgeons)), 2)
})

testthat::test_that("the question 1 answer doesn't give a hidden count away", {
  followed <- list(
    counts = tibble::tibble(late_status = letters[1:4],
                            n_surgeons = c(50, 60, 5, 40)),
    main_number = tibble::tibble(n_below = 105, n_still_some = 60,
                                 pct_still_some = 57.14, lower = 47.1,
                                 upper = 66.8)
  )
  tables <- prepare_follow_tables(followed, 90)
  testthat::expect_false(any(c("n_below", "n_still_some") %in%
                               names(tables$follow)))
  testthat::expect_equal(sum(is.na(tables$follow_counts$n_surgeons)), 2)
  followed$counts$n_surgeons[3] <- 15
  testthat::expect_true("n_below" %in%
                          names(prepare_follow_tables(followed, 90)$follow))
})

testthat::test_that("records can't be kept in a shared folder", {
  testthat::expect_error(stop_on_shared_folder("/Users/x/Dropbox/texas"),
                         "terms")
  testthat::expect_silent(stop_on_shared_folder("/Volumes/drive/texas"))
})

testthat::test_that("failed gates leave only what the plan allows", {
  codes <- sprintf("%010d", 1:40)
  cells <- purrr::map(2010:2017, \(one_year) dplyr::bind_rows(
    make_cells(codes, one_year, 10),
    make_cells(NA, one_year, 500, code_status = "hidden")
  )) |> dplyr::bind_rows()
  steady <- make_rows(codes, 2010:2017)
  blocked <- answer_texas_questions(
    list(sling_cells = cells, surgeon_rows = steady), 2010:2017, 10, 1, FALSE)
  testthat::expect_named(blocked, "coverage")
  shown <- dplyr::filter(cells, .data$code_status == "shown")
  reissued <- dplyr::mutate(steady, surgeon_code = paste0(
    .data$surgeon_code, .data$service_year))
  single_years <- answer_texas_questions(
    list(sling_cells = shown, surgeon_rows = reissued), 2010:2017, 10, 1, FALSE)
  testthat::expect_named(single_years,
                         c("coverage", "code_gate", "volume", "shift"))
})
