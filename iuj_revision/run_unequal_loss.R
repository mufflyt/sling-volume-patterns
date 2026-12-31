# Could Medicare Advantage explain the rise? Read MEDICARE_ADVANTAGE_PLAN.md.
#   Rscript run_unequal_loss.R trial   200 physicians and 50 resamples
#   Rscript run_unequal_loss.R full    everything
# Uses the files run_prepare_inputs.R rebuilt. Everything is read-only, and
# only group results go to tables_2024/unequal_loss. "full" stops unless it
# finds the totals, the rise and the equal-loss percentages in the paper.
purrr::walk(list.files("R", pattern = "^[0-2].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) == 1, script_arguments[1] %in% c("trial", "full"),
  msg = "Say which step: trial or full"
)
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch(
  withCallingHandlers(
    run_unequal_loss(input_paths = default_input_paths(),
                     step = script_arguments[1], verbose = TRUE),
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
