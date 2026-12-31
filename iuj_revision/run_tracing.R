# Is the loss of generalists unusual? Traces urogynecologists the same way.
#   Rscript run_tracing.R check <ABOG roster with dates> [more rosters]
#   Rscript run_tracing.R trial <the same rosters>
#   Rscript run_tracing.R full <the same rosters>
# Definitions are in Part 4 of GENERALIST_PLAN.md. The Medicare database is
# opened read-only. Only group totals are written, to tables_2024/tracing.
purrr::walk(list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE),
            source)

script_arguments <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(
  length(script_arguments) > 0,
  script_arguments[1] %in% c("check", "trial", "full"),
  msg = "Say which step: check, trial or full, then the rosters with dates"
)
run_tracing_analysis(
  input_paths = default_input_paths(),
  roster_paths = path.expand(script_arguments[-1]),
  step = script_arguments[1], known_status = c(78, 232, 31, 57), verbose = TRUE
)
