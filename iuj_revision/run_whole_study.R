# Reruns the whole 2013 to 2023 study on complete files. From this folder:
#   Rscript run_whole_study.R trial   100 clinicians a year
#   Rscript run_whole_study.R full    everything, with the study's own code
# Needs the inputs from run_prepare_inputs.R. Does not need the 2024 file.
source_files <- list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE)
purrr::walk(source_files, source)

requested_step <- commandArgs(trailingOnly = TRUE)[1]
assertthat::assert_that(requested_step %in% c("trial", "full"),
                        msg = "Say which step: trial or full")
run_whole_study(
  default_input_paths(), requested_step,
  read_annual_specialty_volume("inputs/annual_specialty_volume_aug18.csv"),
  read_cms_counts("inputs/cms_sling_row_counts.csv")
)
