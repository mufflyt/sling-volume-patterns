# How often are the paper's name matches wrong? An estimate with fastLink.
# Read FASTLINK_PLAN.md first.
#   Rscript run_fastlink_check.R
# It reads the match saved by run_npi_matching.R (SLING_MATCH_FOLDER, by
# default work_private/npi_validation) and the sling file with every physician
# type. It changes no link, cohort or number. Group totals go to
# tables_2024/fastlink. fastLink can sit in a folder of its own: set
# SLING_FASTLINK_LIBRARY to it.
own_library <- path.expand(Sys.getenv("SLING_FASTLINK_LIBRARY", unset = ""))
if (nzchar(own_library)) .libPaths(c(.libPaths(), own_library))
purrr::walk(list.files("R", pattern = "^[0-4].*\\.R$", full.names = TRUE),
            source)

# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch(
  withCallingHandlers({
    input_paths <- default_input_paths()
    new_paths <- name_new_paths(input_paths)
    new_counts <- count_study(build_study_rows(new_paths))
    # the numbers already reported for every physician type
    assertthat::assert_that(
      new_counts$physicians == 1520, new_counts$slings == 141886,
      abs(new_counts$rise - 16.44) < 0.01,
      msg = "Stop. This isn't the cohort with every physician type"
    )
    run_fastlink_check(
      private_folder = path.expand(Sys.getenv(
        "SLING_MATCH_FOLDER",
        unset = file.path(input_paths$work_folder, "npi_validation")
      )),
      volume_rows = sum_physician_years(load_patient_rows(
        new_paths, c(new_counts$physicians, new_counts$slings), TRUE
      )),
      tables_folder = file.path(input_paths$tables_folder, "fastlink"),
      n_draws = 2000, short_names = "inputs/common_short_names.csv",
      verbose = TRUE
    )
  }, warning = function(raised) {
    message("Warning: ", hide_numbers(conditionMessage(raised)))
    invokeRestart("muffleWarning")
  }),
  error = function(raised) {
    message("Stopped: ", hide_numbers(conditionMessage(raised)))
    quit(save = "no", status = 1)
  }
) |>
  invisible()
