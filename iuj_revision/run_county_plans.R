# Did Medicare Advantage grow more where generalists practice? Read
# COUNTY_PLAN.md.
#   Rscript run_county_plans.R download  three public files, a few MB
#   Rscript run_county_plans.R check     reads every file, shows no result
#   Rscript run_county_plans.R trial     200 physicians and 50 resamples
#   Rscript run_county_plans.R full      everything
# The county files go to SLING_COUNTY_FOLDER (county_files if not set). The
# Medicare database is opened read-only, and only group results go to
# tables_2024/county_plans. "full" stops unless it finds the numbers already in
# the paper.
purrr::walk(list.files("R", pattern = "^[0-2].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) == 1,
  script_arguments[1] %in% c("download", "check", "trial", "full"),
  msg = "Say which step: download, check, trial or full"
)
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch(
  withCallingHandlers(
    run_county_plans(
      input_paths = default_input_paths(),
      county_folder = path.expand(Sys.getenv("SLING_COUNTY_FOLDER",
                                             unset = "county_files")),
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
