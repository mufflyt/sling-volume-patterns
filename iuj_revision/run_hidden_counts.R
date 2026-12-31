# Three added checks on hidden counts. Read HIDDEN_COUNTS_PLAN.md first.
#   Rscript run_hidden_counts.R download   16 national files, one at a time
#   Rscript run_hidden_counts.R national   checks 1 and 2, no physicians
#   Rscript run_hidden_counts.R trial      check 3 on 150 generalists
#   Rscript run_hidden_counts.R full       check 3 on everyone
#   Rscript run_hidden_counts.R retired    the last-year rule on 7 retirements
# "download" keeps the sling rows in the work folder, removes the file that it
# fetched, and stops if under 20 GB would be left. SLING_RETIREMENTS is the path
# of retirement_gold_standard_v1.csv in the isochrones repository; it is only
# read. Group numbers go to tables_2024/hidden_counts. The paper's own numbers
# aren't changed.
purrr::walk(list.files("R", pattern = "^[0-3].*\\.R$", full.names = TRUE),
            source)

requested_step <- commandArgs(trailingOnly = TRUE)[1]
assertthat::assert_that(
  requested_step %in% c("download", "national", "trial", "full", "retired"),
  msg = "Say which step: download, national, trial, full or retired"
)
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
study_paths <- default_input_paths()
tryCatch(
  withCallingHandlers(
    if (requested_step %in% c("download", "national")) {
      run_payment_estimates(
        input_paths = study_paths,
        step = if (requested_step == "download") "download" else "full",
        specialty_files = readr::read_csv(
          "inputs/specialty_payment_addresses.csv", show_col_types = FALSE
        ),
        national_path = "tables/table_s1_ascertainment_by_year.csv",
        verbose = TRUE
      )
    } else if (requested_step == "retired") {
      run_retirement_test(study_paths,
                          path.expand(Sys.getenv("SLING_RETIREMENTS")),
                          expected_doctors = 7, verbose = TRUE)
    } else {
      run_hidden_room(study_paths, requested_step, c(398, 57), verbose = TRUE)
    },
    warning = function(raised) {
      message("Warning: ", hide_numbers(conditionMessage(raised)))
      invokeRestart("muffleWarning")
    }
  ),
  error = function(raised) {
    message("Stopped: ", hide_numbers(conditionMessage(raised)))
    quit(save = "no", status = 1)
  }
)
