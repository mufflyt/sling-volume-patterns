# When were the generalists without Medicare activity last observed in it?
#   Rscript run_last_medicare_year.R trial   150 generalists
#   Rscript run_last_medicare_year.R full    everyone
# Needs the report that run_npi_deactivation.R downloads, in
# SLING_DEACTIVATED_FOLDER. Only group numbers are written, with 1 to 10 hidden.
purrr::walk(list.files("R", pattern = "^[0-3].*\\.R$", full.names = TRUE),
            source)

requested_step <- commandArgs(trailingOnly = TRUE)[1]
assertthat::assert_that(requested_step %in% c("trial", "full"),
                        msg = "Say which step: trial or full")
report_folder <- path.expand(Sys.getenv(
  "SLING_DEACTIVATED_FOLDER",
  unset = file.path("work_private", "npi_deactivated")
))
report_path <- list.files(report_folder, pattern = "\\.(xlsx|csv)$",
                          full.names = TRUE)
assertthat::assert_that(length(report_path) == 1,
                        msg = paste("No single report in", report_folder))
run_last_year_check(default_input_paths(), report_path, requested_step)
