# Did the generalists with no Medicare activity opt out of Medicare?
#   Rscript run_optout_check.R download   get Medicare's free monthly lists
#   Rscript run_optout_check.R check      are the lists complete?
#   Rscript run_optout_check.R trial      150 generalists
#   Rscript run_optout_check.R full       everyone
# The lists go to SLING_OPTOUT_FOLDER (work_private/optout_lists if not set).
# They hold doctors' names, so they stay on this computer. Only a table of
# group counts is written, with counts of 1 to 10 hidden.
purrr::walk(list.files("R", pattern = "^[0-3].*\\.R$", full.names = TRUE),
            source)

requested_step <- commandArgs(trailingOnly = TRUE)[1]
assertthat::assert_that(
  requested_step %in% c("download", "check", "trial", "full"),
  msg = "Say which step: download, check, trial or full"
)
optout_folder <- path.expand(Sys.getenv(
  "SLING_OPTOUT_FOLDER", unset = file.path("work_private", "optout_lists")
))
if (requested_step == "download") {
  download_optout_lists(optout_folder)
} else {
  run_optout_check(default_input_paths(), optout_folder, requested_step)
}
