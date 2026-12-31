# Adds 2010 to 2012 as a supporting check. Read EARLIER_YEARS_PLAN.md first.
#   Rscript run_earlier_years.R download  (14 specialty files, data.cms.gov)
#   Rscript run_earlier_years.R check     (reads the files, shows no results)
#   Rscript run_earlier_years.R trial
#   Rscript run_earlier_years.R full
# "download" takes one file at a time: it keeps the sling rows in the work
# folder, removes the file it fetched, and stops if under 20 GB would be left
# on the drive. Files that were already there are never removed.
# Set SLING_RAW_FOLDER to a folder on the drive to use. The 2012 surgeon file
# (Medicare_Provider_Util_Payment_PUF_CY2012.txt) goes there too. If it isn't
# there or in the Medicare database, part 2 is left out and part 1 still runs.
# Uses the files run_prepare_inputs.R rebuilt. Everything is read-only.
# Group totals go to tables_2024/earlier_years. The main analysis is unchanged,
# and "trial" and "full" stop unless 2013 to 2023 still has 1,507 physicians
# and 139,296 services.
purrr::walk(list.files("R", pattern = "^[0-2].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) == 1,
  script_arguments %in% c("download", "check", "trial", "full"),
  msg = "Say which step: download, check, trial or full"
)
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch(
  withCallingHandlers(
    run_earlier_years(
      input_paths = default_input_paths(), step = script_arguments,
      specialty_files = readr::read_csv("inputs/specialty_file_addresses.csv",
                                        show_col_types = FALSE),
      ascertainment_path = "tables/table_s1_ascertainment_by_year.csv",
      known_totals = c(1507, 139296), least_2012_rows = 9e6,
      n_resamples = 1000, seed = 57288, verbose = TRUE
    ),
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
