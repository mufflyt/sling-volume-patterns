# Does being seen in one or both starting years explain the difference between
# urogynecologists and generalists?
#   Rscript run_starting_years.R check <ABOG roster with dates> [more rosters]
#   Rscript run_starting_years.R trial <the same rosters>
#   Rscript run_starting_years.R full <the same rosters>
# Definitions are in Part 5 of GENERALIST_PLAN.md. The Medicare database is
# opened read-only. Only group totals are written, to
# tables_2024/starting_years. "full" stops unless the 398 generalists and the
# main ratio come out as already reported.
purrr::walk(list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) > 0,
  script_arguments[1] %in% c("check", "trial", "full"),
  msg = "Say which step: check, trial or full, then the rosters with dates"
)
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch(
  withCallingHandlers(
    run_tracing_analysis(
      input_paths = default_input_paths(),
      roster_paths = path.expand(script_arguments[-1]),
      step = script_arguments[1], known_status = c(78, 232, 31, 57),
      known_ratio = c(2.38, 1.92, 2.96), tables_subfolder = "starting_years",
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
