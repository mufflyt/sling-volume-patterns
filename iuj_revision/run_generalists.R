# Which generalists stayed visible as sling surgeons? From this folder:
#   Rscript run_generalists.R check   are the characteristics known evenly?
#   Rscript run_generalists.R trial   150 physicians
#   Rscript run_generalists.R full    everything
#   Rscript run_generalists.R activity-check, activity-trial, activity-full
#     did the others leave practice, or only do fewer slings?
# The definitions are in GENERALIST_PLAN.md. Uses 2013 to 2023 only, so it
# does not need the 2024 file.
source_files <- list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE)
purrr::walk(source_files, source)

input_paths <- default_input_paths()
requested_step <- commandArgs(trailingOnly = TRUE)[1]
all_steps <- c("check", "trial", "full")
assertthat::assert_that(
  requested_step %in% c(all_steps, paste0("activity-", all_steps)),
  msg = "Say which step: check, trial, full or activity-check, -trial, -full"
)
if (startsWith(requested_step, "activity-")) {
  run_activity_analysis(input_paths, sub("activity-", "", requested_step))
} else {
  run_generalist_analysis(input_paths, requested_step)
}
