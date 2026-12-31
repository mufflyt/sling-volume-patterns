# Texas outpatient surgery records. Read TEXAS_PLAN.md first.
# Tyler accepts the state's terms and downloads the files. Nothing here does.
#   export TEXAS_FOLDER=/path/to/the/state/files   (not in Dropbox)
#   export TEXAS_WORK_FOLDER=/path/to/a/work/folder (not in Dropbox)
#   Rscript run_texas.R check   (column names only)
#   Rscript run_texas.R trial   (two files; percentage with a surgeon's code)
#   Rscript run_texas.R full    (every file)
# Totals go to tables_2024/texas. The main analysis is not touched.
purrr::walk(list.files("R", pattern = "^[0-3].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) == 1,
  script_arguments %in% c("check", "trial", "full"),
  nchar(Sys.getenv("TEXAS_FOLDER")) > 0,
  nchar(Sys.getenv("TEXAS_WORK_FOLDER")) > 0,
  msg = "Set the two folders, then say which step: check, trial or full"
)
run_texas_check(
  step = script_arguments, texas_folder = Sys.getenv("TEXAS_FOLDER"),
  tables_folder = "tables_2024", work_folder = Sys.getenv("TEXAS_WORK_FOLDER"),
  least_visits = 2e6, n_resamples = 1000, seed = 57288, verbose = TRUE
)
