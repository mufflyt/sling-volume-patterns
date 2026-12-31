# Adds 2024 to the sling cohort. From this folder:
#   Rscript run_2024_update.R check   before any download: are the inputs there?
#   Rscript run_2024_update.R trial   100 clinicians a year
#   Rscript run_2024_update.R full    everything; stops if a year has fewer
#                                     sling rows than Medicare publishes, or
#                                     if 2013 to 2017 stop matching the paper
# Paths come from these variables; the defaults follow the study repository.
source_files <- list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE)
purrr::walk(source_files, source)

input_paths <- default_input_paths()
requested_step <- commandArgs(trailingOnly = TRUE)[1]
assertthat::assert_that(
  requested_step %in% c("check", "trial", "full"),
  msg = "Say which step: check, trial or full"
)
if (requested_step == "check") {
  check_update_inputs(input_paths[c("repo", "cache", "abog", "abu",
                                    "certyear")])
} else {
  run_sling_update(
    input_paths, requested_step,
    read_annual_specialty_volume("inputs/annual_specialty_volume_aug18.csv"),
    read_cms_counts("inputs/cms_sling_row_counts.csv")
  )
}
