# Shows what a person's marks on the AI's answers would change. Writes nothing.
#   Rscript run_person_answers.R <calibration folder> <marked Excel file>
purrr::walk(list.files("R", pattern = "^[0-3].*\\.R$", full.names = TRUE),
            source)
given <- path.expand(commandArgs(trailingOnly = TRUE))
assertthat::assert_that(length(given) == 2,
                        msg = "Give the calibration folder and the marked file")
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch({
  volume_rows <- sum_physician_years(
    load_patient_rows(default_input_paths(), c(1507, 139296), TRUE)
  )
  use_person_marks(given[1], volume_rows, known_rise = 16.4,
                   marked_path = given[2], verbose = TRUE)
}, error = function(raised) {
  message("Stopped: ", hide_numbers(conditionMessage(raised)))
  quit(save = "no", status = 1)
}) |>
  invisible()
