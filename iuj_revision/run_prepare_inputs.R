# Rebuilds the yearly sling file and both rosters from files already on this
# computer. Stops unless every year has as many sling rows as Medicare
# publishes, and unless the published surgeon counts can be reproduced. The
# published 2018 to 2023 files were cut off, so those years are cut the same way
# before they are compared.
#   Rscript run_prepare_inputs.R <urology roster csv> <gynecologist roster csv>...
# Several gynecologist rosters may be given; the best match is kept.
# Set SLING_REPO and, if needed, SLING_MEDICARE_DB first.
source_files <- list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE)
purrr::walk(source_files, source)

roster_paths <- path.expand(commandArgs(trailingOnly = TRUE))
assertthat::assert_that(
  length(roster_paths) >= 2,
  msg = "Give the urology roster, then at least one gynecologist roster"
)
input_paths <- default_input_paths()
prepare_study_inputs(
  study_repo = input_paths$repo,
  medicare_database = input_paths$medicare_database,
  urology_roster = roster_paths[1], abog_candidates = roster_paths[-1],
  work_folder = input_paths$work_folder,
  published_volume = read_annual_specialty_volume(
    "inputs/annual_specialty_volume_aug18.csv"
  ),
  cms_counts = read_cms_counts("inputs/cms_sling_row_counts.csv"),
  cut_off_years = 2018:2023,
  tables_folder = file.path(input_paths$tables_folder, "checks")
)
