# An AI reviewer answers the check sheet in a copy that says so.
#   Rscript run_ai_check.R start  <calibration folder> <new folder>
#   Rscript run_ai_check.R finish <calibration folder> <the same folder>
# Between the two, one fresh reviewer follows AI_CHECK_BRIEF.md.
purrr::walk(list.files("R", pattern = "^[0-3].*\\.R$", full.names = TRUE),
            source)
given <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(length(given) == 3,
                        given[1] %in% c("start", "finish"),
                        msg = "Give start or finish, then the two folders")
folders <- path.expand(given[2:3])
if (given[1] == "start") {
  start_ai_check(folders[1], folders[2], verbose = TRUE)
} else {
  print(as.data.frame(finish_ai_check(folders[1], folders[2], verbose = TRUE)),
        row.names = FALSE)
}
