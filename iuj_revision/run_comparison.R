# Is the loss of generalists particular to slings? From this folder:
#   Rscript run_comparison.R check   is every sling surgeon in the active list?
#   Rscript run_comparison.R trial   5,000 physicians, sling surgeons first, so
#                                    its numbers are not for use
#   Rscript run_comparison.R full    everything
# Definitions are in Part 3 of GENERALIST_PLAN.md. Uses 2013 to 2023 only.
source_files <- list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE)
purrr::walk(source_files, source)

requested_step <- commandArgs(trailingOnly = TRUE)[1]
assertthat::assert_that(requested_step %in% c("check", "trial", "full"),
                        msg = "Say which step: check, trial or full")
run_comparison_analysis(default_input_paths(), requested_step)
