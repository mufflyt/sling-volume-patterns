# Written before R/15_medicaid_count.R. Every row and NPI is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)

fixture_rows <- readr::read_csv(
  testthat::test_path("fixtures",
                      "medicaid_facility_beside_surgeon_hall_of_shame.csv"),
  col_types = readr::cols(.default = readr::col_character())
)

make_spending_rows <- function() {
  dplyr::bind_rows(
    fixture_rows,
    tibble::tribble(
      ~BILLING_PROVIDER_NPI_NUM, ~SERVICING_PROVIDER_NPI_NUM, ~HCPCS_CODE,
      ~CLAIM_FROM_MONTH, ~TOTAL_PATIENTS, ~TOTAL_CLAIM_LINES, ~TOTAL_PAID,
      "1900000002", "1000000011", "57288", "2018-03", "12", "13", "8000",
      "1900000002", "1000000022", " 57288", "2019-05", "20", "21", "100",
      "1900000003", "1000000033", "57288", "2019-06", "12", "16", "100",
      "1900000003", "", "57288", "2019-06", "15", "17", "100",
      "1900000004", "1000000044", "57288", "2024-01", "12", "12", "100",
      "1900000005", "1777777777", "57288", "2024-02", "12", "12", "100",
      "1900000006", "1000000055", "99213", "2024-02", "5", "3", "7e12",
      "1900000006", "1000000055", "52000", "2024-12", "30", "", "1"
    )
  )
}

make_nppes_file <- function() {
  # the real file has 330 columns; the reader must pick by name
  taxonomy_names <- paste0("Healthcare Provider Taxonomy Code_", 1:15)
  empty_taxonomies <- stats::setNames(
    as.list(rep(NA_character_, 15)), taxonomy_names
  )
  person <- function(npi, entity, first_code, second_code = NA) {
    row_values <- empty_taxonomies
    row_values[[1]] <- first_code
    row_values[[2]] <- second_code
    tibble::as_tibble(c(list(NPI = npi, `Entity Type Code` = entity,
                             `Provider First Name` = "Made, \"Up\""),
                        row_values))
  }
  nppes_path <- tempfile("npidata_pfile_20050523-", fileext = ".csv")
  readr::write_csv(dplyr::bind_rows(
    person("1000000011", "1", "207V00000X"),
    person("1000000022", "1", "208D00000X", "208800000X"),
    person("1000000033", "1", "207VF0040X"),
    person("1000000044", "1", "207RC0000X"),
    person("1000000099", "1", "363AS0400X"),
    person("1900000001", "2", "261QA1903X"),
    person("1555555555", "1", "207V00000X")
  ), nppes_path, na = "")
  nppes_path
}

make_spending_database <- function(spending_rows,
                                   patient_name = "TOTAL_PATIENTS",
                                   claim_name = "TOTAL_CLAIM_LINES") {
  database_path <- tempfile("spending", fileext = ".sqlite")
  connection <- DBI::dbConnect(RSQLite::SQLite(), database_path)
  on.exit(DBI::dbDisconnect(connection))
  names(spending_rows)[5:6] <- c(patient_name, claim_name)
  DBI::dbWriteTable(connection, "spending", as.data.frame(spending_rows))
  database_path
}

cohort_volume <- tibble::tribble(
  ~Rndrng_NPI, ~puf_year, ~specialty_group, ~annual_sling_count,
  "1000000011", 2018L, "General OB/GYN", 14,
  "1000000011", 2022L, "URPS (OB/GYN)", 20,
  "1666666666", 2018L, "Urology", 12
)

run_test_count <- function(spending_rows = make_spending_rows(),
                           step = "full", nppes_path = make_nppes_file(),
                           expected_rows = nrow(spending_rows), ...) {
  tables_folder <- tempfile("tables")
  count_medicaid_slings(
    medicaid_source = list(
      path = make_spending_database(spending_rows, ...), table = "spending"
    ),
    nppes_path = nppes_path, cohort_volume = cohort_volume,
    urogynecologist_ids = c("1000000011", "1000000033"),
    tables_folder = tables_folder, step = step,
    expected_rows = expected_rows, verbose = FALSE
  )
}

testthat::test_that("the file check shows what the file drops", {
  file_checks <- run_test_count()$file_checks
  whole_file <- dplyr::filter(file_checks, rows_checked == "Whole file")
  slings <- dplyr::filter(file_checks, rows_checked == "Slings (57288)")
  testthat::expect_equal(whole_file$n_rows, 11)
  testthat::expect_equal(whole_file$smallest_claims, 3)
  testthat::expect_equal(whole_file$rows_under_12_claims, 1)
  testthat::expect_equal(whole_file$rows_under_12_both, 1)
  testthat::expect_equal(whole_file$rows_without_a_number, 1)
  testthat::expect_equal(whole_file$last_month, "2024-12")
  testthat::expect_equal(slings$n_rows, 9)
  testthat::expect_equal(slings$smallest_claims, 12)
  testthat::expect_equal(slings$smallest_patients, 12)
})

testthat::test_that("years count claims, people, organizations and surgeons", {
  yearly <- run_test_count()$yearly
  testthat::expect_equal(yearly$year, 2018:2024)
  first_year <- dplyr::filter(yearly, year == 2018)
  testthat::expect_equal(first_year$n_rows, 4)
  testthat::expect_equal(first_year$n_claims, 54)
  testthat::expect_equal(first_year$n_servicing_npis, 3)
  testthat::expect_equal(first_year$n_billing_npis, 2)
  testthat::expect_equal(first_year$n_people, 2)
  testthat::expect_equal(first_year$n_organizations, 1)
  testthat::expect_equal(first_year$n_surgeons, 1)
  testthat::expect_equal(first_year$surgeon_claims, 27)
  testthat::expect_equal(first_year$paper_surgeons_in_medicare, 2)
  # a year without slings is a zero, not a missing row
  testthat::expect_equal(dplyr::filter(yearly, year == 2021)$n_rows, 0)
  testthat::expect_equal(sum(yearly$n_claims), 132)
})

testthat::test_that("surgeons are split into the paper's and new ones", {
  surgeon_groups <- run_test_count()$surgeon_groups
  testthat::expect_equal(sum(surgeon_groups$n_surgeons), 3)
  testthat::expect_equal(
    surgeon_groups$surgeon_group[surgeon_groups$in_paper], "URPS (OB/GYN)"
  )
  testthat::expect_setequal(
    surgeon_groups$surgeon_group[!surgeon_groups$in_paper],
    c("Certified urogynecologist", "Urologist")
  )
})

testthat::test_that("hall of shame: facility and assistant beside a surgeon", {
  counted <- run_test_count(fixture_rows)
  testthat::expect_equal(
    counted$servicing_types$n_claims[
      match(c("Surgeon", "Assistant or nurse", "Surgery center"),
            counted$servicing_types$servicing_type)
    ], c(14, 12, 15)
  )
  testthat::expect_equal(nrow(counted$double_counting), 1)
  testthat::expect_true(counted$double_counting$has_surgeon)
  testthat::expect_true(counted$double_counting$has_organization)
  testthat::expect_true(counted$double_counting$has_other_person)
  testthat::expect_equal(counted$double_counting$n_claims, 41)
  testthat::expect_equal(counted$double_counting$surgeon_claims, 14)
})

testthat::test_that("both sets of column names are read", {
  counted <- run_test_count(patient_name = "TOTAL_UNIQUE_BENEFICIARIES",
                            claim_name = "TOTAL_CLAIMS")
  testthat::expect_equal(sum(counted$yearly$n_claims), 132)
})

testthat::test_that("every claim lands in one type, blanks and unknowns too", {
  servicing_types <- run_test_count()$servicing_types
  testthat::expect_equal(sum(servicing_types$n_claims), 132)
  testthat::expect_true(all(c("No servicing number", "Not in NPPES",
                              "Other person") %in%
                              servicing_types$servicing_type))
})

testthat::test_that("without NPPES the paper and the rosters still work", {
  counted <- run_test_count(nppes_path = NA_character_)
  testthat::expect_equal(sum(counted$surgeon_groups$n_surgeons), 2)
  testthat::expect_true("Not looked up" %in%
                          counted$servicing_types$servicing_type)
})

testthat::test_that("the rule fixed in advance decides if there is enough", {
  enough <- tibble::tibble(year = 2018:2024, n_surgeons = 30)
  testthat::expect_true(judge_medicaid_count(enough, 100)$is_enough)
  testthat::expect_false(judge_medicaid_count(enough, 99)$is_enough)
  enough$n_surgeons[3] <- 29
  testthat::expect_false(judge_medicaid_count(enough, 100)$is_enough)
  testthat::expect_false(run_test_count()$reading$is_enough)
})

testthat::test_that("no slings at all is an answer, not a crash", {
  other_codes <- dplyr::filter(make_spending_rows(),
                               stringr::str_trim(HCPCS_CODE) != "57288")
  counted <- run_test_count(other_codes)
  testthat::expect_equal(sum(counted$yearly$n_claims), 0)
  testthat::expect_equal(sum(counted$surgeon_groups$n_surgeons), 0)
  testthat::expect_false(counted$reading$is_enough)
})

testthat::test_that("a cut-off file or a repeated row stops the run", {
  testthat::expect_error(run_test_count(expected_rows = 238015729), "cut off")
  repeated <- dplyr::bind_rows(make_spending_rows(), fixture_rows[1, ])
  testthat::expect_error(run_test_count(repeated), "repeated")
})

testthat::test_that("trial reads 2018 only and skips the row total", {
  counted <- run_test_count(step = "trial", expected_rows = 238015729)
  testthat::expect_equal(sum(counted$yearly$n_claims), 54)
})

testthat::test_that("the source file is not changed and no NPI is written", {
  database_path <- make_spending_database(make_spending_rows())
  before <- unname(tools::md5sum(database_path))
  tables_folder <- tempfile("tables")
  testthat::expect_message(count_medicaid_slings(
    list(path = database_path, table = "spending"), make_nppes_file(),
    cohort_volume, "1000000033", tables_folder, "full", 11, TRUE
  ), "Slings")
  testthat::expect_equal(unname(tools::md5sum(database_path)), before)
  written <- list.files(tables_folder, recursive = TRUE, full.names = TRUE)
  testthat::expect_true(any(stringr::str_detect(written, "yearly")))
  written_text <- unlist(purrr::map(written, readr::read_lines))
  testthat::expect_false(any(stringr::str_detect(written_text,
                                                 "\\b1\\d{9}\\b")))
})

testthat::test_that("two mounted drives stop the search", {
  drive_folder <- tempfile("drives")
  purrr::walk(file.path(drive_folder, c("a", "b")), dir.create,
              recursive = TRUE)
  file.create(file.path(drive_folder, "a", "x.duckdb"))
  pattern <- file.path(drive_folder, "*", "x.duckdb")
  testthat::expect_match(find_one_file(pattern, "Medicaid file"), "x.duckdb")
  file.create(file.path(drive_folder, "b", "x.duckdb"))
  testthat::expect_error(find_one_file(pattern, "Medicaid file"), "2 places")
  testthat::expect_error(find_one_file(file.path(drive_folder, "none"),
                                       "Medicaid file"), "not found")
})
