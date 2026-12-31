# Does the result depend on when a surgeon counts as a urogynecologist? Read
# CERTIFICATION_TIMING_PLAN.md.
#   Rscript run_certification_timing.R trial <ABOG rosters with dates>
#   Rscript run_certification_timing.R full  <the same rosters>
# Set SLING_UROLOGY_YEARS to a file with npi and cert_year if the urology board
# gives the years. Only group results go to tables_2024/certification_timing.
# "full" stops unless it finds the numbers already in the paper.
purrr::walk(list.files("R", pattern = "^[0-3].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) > 1, script_arguments[1] %in% c("trial", "full"),
  msg = "Say which step, trial or full, then the rosters with dates"
)
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch(
  withCallingHandlers(
    run_certification_timing(
      input_paths = default_input_paths(),
      roster_paths = path.expand(script_arguments[-1]),
      urology_path = path.expand(Sys.getenv("SLING_UROLOGY_YEARS",
                                            unset = NA)),
      step = script_arguments[1], verbose = TRUE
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
