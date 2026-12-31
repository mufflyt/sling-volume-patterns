# Makes one Excel sheet for a person to fill in, from the ledger. It looks
# nothing up and changes no other file.
#   Rscript run_check_sheet.R <calibration folder>
purrr::walk(list.files("R", pattern = "^[0-3].*\\.R$", full.names = TRUE),
            source)
folder_given <- commandArgs(trailingOnly = TRUE)
assertthat::assert_that(length(folder_given) == 1,
                        msg = "Give the calibration folder")
write_check_sheet(sheet_folder = path.expand(folder_given), n_certificate = 9,
                  n_reviewers_differ = 8, verbose = TRUE) |>
  invisible()
