# Every physician type that did a sling. Read ALL_PHYSICIAN_TYPES_PLAN.md first.
#   Rscript run_all_physician_types.R count      what the paper left out
#   Rscript run_all_physician_types.R trial      the study on 100 a year
#   Rscript run_all_physician_types.R study      the whole study, and 2024
#   Rscript run_all_physician_types.R followup <board rosters with dates>
#   Rscript run_all_physician_types.R appendix <the same rosters>
#   Rscript run_all_physician_types.R marks <calibration folder> <marked file>
# "count" comes first. It stops unless the paper's own numbers come back, then
# writes a new sling file in the work folder, which stays on this computer.
# Group totals go to tables_2024/all_physician_types. The paper's own files and
# tables are only read.
purrr::walk(list.files("R", pattern = "^[0-4].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) > 0,
  script_arguments[1] %in% c("count", "trial", "study", "followup",
                              "appendix", "marks"),
  msg = "Say which step: count, trial, study, followup, appendix or marks"
)
# physician numbers must not reach the log, not even inside a warning
hide_numbers <- function(any_text) {
  stringr::str_replace_all(any_text, "\\b1\\d{9}\\b", "[number hidden]")
}
tryCatch(
  withCallingHandlers(
    if (script_arguments[1] == "marks") {
      # what the hand check of 16 surgeons would change; nothing is written
      new_paths <- name_new_paths(default_input_paths())
      new_counts <- count_study(build_study_rows(new_paths))
      use_person_marks(
        path.expand(script_arguments[2]), sum_physician_years(load_patient_rows(
          new_paths, c(new_counts$physicians, new_counts$slings), TRUE
        )), known_rise = round(new_counts$rise, 1),
        marked_path = path.expand(script_arguments[3]), verbose = TRUE
      )
    } else run_physician_types(
      input_paths = default_input_paths(), step = script_arguments[1],
      known_counts = list(physicians = 1507, slings = 139296,
                          generalists = 398, observed_again = 78),
      cms_counts = read_cms_counts("inputs/cms_sling_row_counts.csv"),
      verbose = TRUE, roster_paths = path.expand(script_arguments[-1]),
      county_folder = path.expand(Sys.getenv("SLING_COUNTY_FOLDER",
                                             unset = "county_files"))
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
