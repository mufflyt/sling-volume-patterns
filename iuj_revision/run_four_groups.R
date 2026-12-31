# Splits the follow-up into general urologists, general OB/GYNs, and
# urogynecologists trained in OB/GYN or in urology.
#   Rscript run_four_groups.R check <ABOG roster with dates> [more rosters]
#   Rscript run_four_groups.R trial <the same rosters>
#   Rscript run_four_groups.R full <the same rosters>
# Definitions are in Part 6 of GENERALIST_PLAN.md. The Medicare database is
# opened read-only. Only group totals are written, to
# tables_2024/four_groups. "full" stops unless the 398 generalists, the
# main ratio and the four group counts come out as already reported.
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
      known_ratio = c(2.38, 1.92, 2.96), tables_subfolder = "four_groups",
      verbose = TRUE, known_group_counts = c(213, 40, 39, 39)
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
