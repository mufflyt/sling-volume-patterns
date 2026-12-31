# Finds subspecialty certification dates for the whole study. Run it after
# run_prepare_inputs.R, with every ABOG roster that may hold a sub1startdate
# column. Takes only dates that give the paper's certification-gated share.
#   Rscript run_certification_years.R <gynecologist roster csv>...
# If no roster passes, the whole study still runs and marks those values.
source_files <- list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE)
purrr::walk(source_files, source)

roster_paths <- unique(path.expand(commandArgs(trailingOnly = TRUE)))
prepare_certification_years(
  default_input_paths(), roster_paths,
  published_volume = read_annual_specialty_volume(
    "inputs/annual_specialty_volume_aug18.csv"
  ),
  published_gated = readr::read_csv("inputs/published_gated_share.csv",
                                    show_col_types = FALSE),
  cut_off_years = 2018:2023, max_gap_points = 1
)
