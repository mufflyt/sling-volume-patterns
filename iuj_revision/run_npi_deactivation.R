# Do the generalists with no Medicare activity have a deactivated NPI?
#   Rscript run_npi_deactivation.R download   get the registry's free report
#   Rscript run_npi_deactivation.R check      is the report complete?
#   Rscript run_npi_deactivation.R trial      150 generalists
#   Rscript run_npi_deactivation.R full       everyone
# The report goes to SLING_DEACTIVATED_FOLDER (work_private/npi_deactivated if
# not set). Only a table of group counts is written, with 1 to 10 hidden.
purrr::walk(list.files("R", pattern = "^[0-3].*\\.R$", full.names = TRUE),
            source)

requested_step <- commandArgs(trailingOnly = TRUE)[1]
assertthat::assert_that(
  requested_step %in% c("download", "check", "trial", "full"),
  msg = "Say which step: download, check, trial or full"
)
report_folder <- path.expand(Sys.getenv(
  "SLING_DEACTIVATED_FOLDER",
  unset = file.path("work_private", "npi_deactivated")
))
if (requested_step == "download") {
  download_deactivation_report(report_folder)
} else {
  report_path <- list.files(report_folder, pattern = "\\.(xlsx|csv)$",
                            full.names = TRUE)
  assertthat::assert_that(
    length(report_path) == 1,
    msg = paste("Run the download step first. No single report in",
                report_folder)
  )
  run_deactivation_check(default_input_paths(), report_path, requested_step)
}
