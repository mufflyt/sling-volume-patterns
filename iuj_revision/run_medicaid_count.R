# How many slings and surgeons are in the Medicaid spending file?
#   Rscript run_medicaid_count.R check   is the file whole? (reads one total)
#   Rscript run_medicaid_count.R trial   2018 only
#   Rscript run_medicaid_count.R full    2018 to 2024
# Definitions are in MEDICAID_COUNT_PLAN.md. The Medicaid file is opened
# read-only. Only group totals are written, to tables_2024/medicaid.
# MEDICAID_DB and MEDICAID_TABLE name another copy of the file.
# MEDICAID_NPPES is the path to npidata_pfile_*.csv (not the fileheader).
purrr::walk(list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE),
            source)

requested_step <- commandArgs(trailingOnly = TRUE)[1]
assertthat::assert_that(requested_step %in% c("check", "trial", "full"),
                        msg = "Say which step: check, trial or full")
nppes_path <- path.expand(Sys.getenv("MEDICAID_NPPES"))
assertthat::assert_that(nzchar(nppes_path),
                        msg = "Set MEDICAID_NPPES to the npidata_pfile CSV")

input_paths <- default_input_paths()
cohort_volume <- classify_cohort(
  load_study_code(input_paths$repo),
  dplyr::filter(read_cached_rows(input_paths$cache), puf_year <= 2023),
  input_paths
)$provider_volume
n_cohort <- dplyr::n_distinct(cohort_volume$Rndrng_NPI)
assertthat::assert_that(
  n_cohort == 1507,
  msg = paste("The cohort has", n_cohort, "physicians, not the paper's 1,507")
)
sling_counts <- count_medicaid_slings(
  medicaid_source = find_medicaid_source(),
  nppes_path = nppes_path, cohort_volume = cohort_volume,
  urogynecologist_ids = read_urogynecologist_ids(input_paths, cohort_volume),
  tables_folder = file.path(
    input_paths$tables_folder,
    if (requested_step == "full") "medicaid" else "medicaid_trial"
  ),
  step = requested_step
)
if (requested_step == "check") print(sling_counts)
