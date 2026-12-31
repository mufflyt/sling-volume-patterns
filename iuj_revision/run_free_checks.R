# Three checks on the sling study. Read FREE_CHECKS_PLAN.md first.
#   Rscript run_free_checks.R trial  <ABOG rosters with dates>
#   Rscript run_free_checks.R full   <the same rosters>
#   Rscript run_free_checks.R sample   (set MEDICAID_NPPES to npidata_pfile)
#   Rscript run_free_checks.R score    (after both sheets are filled in)
# Uses the files run_prepare_inputs.R rebuilt. Everything is read-only.
# Group totals go to tables_2024/free_checks. The sheets with names and the
# answer key go to work_private/hand_check and stay on this computer.
# "full" stops unless it finds the 1,507 physicians, 139,296 services and the
# rise of 16.4 points already reported.
purrr::walk(list.files("R", pattern = "^[0-2].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) > 0,
  script_arguments[1] %in% c("trial", "full", "sample", "score"),
  msg = "Say which step: trial, full, sample or score"
)
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch(
  withCallingHandlers(
    run_free_checks(
      input_paths = default_input_paths(),
      roster_paths = path.expand(script_arguments[-1]),
      step = script_arguments[1],
      ascertainment_path = "tables/table_s1_ascertainment_by_year.csv",
      nppes_path = path.expand(Sys.getenv("MEDICAID_NPPES", unset = NA)),
      known_totals = c(1507, 139296), known_rise = 16.4,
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
) |>
  invisible()
