# A read-only validation of better matching to the OB/GYN board's list. It
# changes no crosswalk, cohort or number. Read NPI_MATCHING_PLAN.md first.
#   Rscript run_npi_matching.R check  <board list>
#   Rscript run_npi_matching.R trial  <the same list>
#   Rscript run_npi_matching.R full   <the same list>
# Then, one at a time, only once the step before has been read:
#   calibrate  draws the surgeons who are looked up first, and their sheets
#   adjudicate checks that every look-up is accounted for, then makes the two
#              reviewers' sheets
#   account    writes the ledger, the precision and the discrepancies
#   learn      reads those sheets and measures the clues
#   freeze     fixes the points and limits for good
#   test       draws the sealed sample from surgeons nobody has looked up
#   judge      scores it: 300 or more settled links and none wrong to pass
# The board list must include the people the old matching could not link
# (canonical_abog_npi_refreshed_2026.csv, or a copy with the same columns).
# Set MEDICAID_NPPES to the unzipped npidata_pfile and SLING_DOCTOR_FILES to
# the folder with Medicare's doctor files. Everything is read-only.
# Names and numbers go to work_private/npi_validation and stay on this
# computer. Totals go to tables_2024/npi_validation.
purrr::walk(list.files("R", pattern = "^[0-2].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) == 2,
  script_arguments[1] %in% c("check", "trial", "full", check_stages),
  msg = paste("Say which step (check, trial, full,",
              paste0(paste(check_stages, collapse = ", "), "),"),
              "then the board list")
)
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch(
  withCallingHandlers(
    run_npi_matching(
      input_paths = default_input_paths(),
      roster_path = path.expand(script_arguments[2]),
      nppes_path = path.expand(Sys.getenv("MEDICAID_NPPES", unset = NA)),
      step = script_arguments[1], known_totals = c(1507, 139296),
      known_rise = 16.4, n_calibration = 100, n_test = 360,
      short_names = "inputs/common_short_names.csv",
      verbose = TRUE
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
) |>
  invisible()
