# The NPI deactivation check from files to a table. Every doctor is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")

# 300 made-up generalists, of whom 201 to 300 stopped (from the opt-out test)
input_code <- as.list(
  parse(testthat::test_path("test-medicare-optout-run.R"))
)
is_builder <- purrr::map_lgl(input_code, function(expression) {
  startsWith(deparse(expression)[1], "write_optout_inputs <-")
})
eval(input_code[[which(is_builder)]])

testthat::test_that("the deactivation check runs from files to a table", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  inputs <- write_optout_inputs()
  report_path <- file.path(inputs$work_folder, "report.xlsx")
  dir.create(inputs$work_folder, showWarnings = FALSE, recursive = TRUE)
  # 40 closed in 2019, 30 in 2025, and 200 who are not in the study
  sheet_rows <- tibble::tibble(
    a = c("NPPES Deactivated Records", "NPI", 1000000201:1000000270,
          1500000001:1500000200),
    b = c(NA, "NPPES Deactivation Date", rep("05/03/2019", 40),
          rep("02/01/2025", 30), rep("01/01/2010", 200))
  )
  openxlsx::write.xlsx(sheet_rows, report_path, colNames = FALSE)
  run_step <- function(step, expected_counts = c(398, 57)) {
    run_deactivation_check(inputs, report_path, step, expected_counts,
                           smallest_report = 200, verbose = FALSE)
  }
  testthat::expect_equal(run_step("check")$n_rows, 270L)
  testthat::expect_equal(sum(as.numeric(run_step("trial")$n_group)), 150)
  testthat::expect_error(run_step("full"), "Found 300 generalists, 100")
  full_table <- run_step("full", c(300, 100))
  testthat::expect_equal(full_table$practice_status, status_levels[c(2, 4)])
  testthat::expect_equal(full_table$n_deactivated, c("0", "70"))
  testthat::expect_equal(full_table$n_deactivated_by_date, c("0", "40"))
  saved_table <- readr::read_file(file.path(
    inputs$tables_folder, "generalists", "activity", "npi_deactivated.csv"
  ))
  testthat::expect_no_match(saved_table, "1[05]0{3}")
})
