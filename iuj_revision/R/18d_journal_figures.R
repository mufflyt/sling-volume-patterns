# The paper's four figures as the journal wants them: separate TIFF files,
# RGB, 800 dpi, with small panel letters. The drawings are the same.

#' @noRd
read_journal_input <- function(input_folder, file_name, verbose) {
  file_path <- file.path(input_folder, file_name)
  assertthat::assert_that(file.exists(file_path),
                          msg = paste("Missing file:", file_path))
  log_step("Reading ", file_path, verbose = verbose)
  readr::read_csv(file_path, show_col_types = FALSE)
}

#' @noRd
save_journal_tiff <- function(figure, figure_path, width_in, height_in,
                              dots_per_inch, largest_mb, verbose) {
  ggplot2::ggsave(figure_path, figure, device = ragg::agg_tiff,
                  width = width_in, height = height_in, dpi = dots_per_inch,
                  bg = "white", compression = "lzw+p")
  size_mb <- file.size(figure_path) / 1024^2
  assertthat::assert_that(
    size_mb <= largest_mb,
    msg = sprintf("Stop. %s is %.2f MB, over the journal's limit of %s MB.",
                  basename(figure_path), size_mb, largest_mb)
  )
  log_step(sprintf("Wrote %s (%.0f KB, %s dpi)", normalizePath(figure_path),
                   size_mb * 1024, dots_per_inch), verbose = verbose)
  figure_path
}

#' Write the paper's figures as the journal's TIFF files
#'
#' Draws Figures 1 to 4 from the saved group totals and writes each one as a
#' separate TIFF file. The drawings match `make_four_group_figures()`, except
#' that the panels of Figure 3 are lettered a and b. Inputs, checks and file
#' paths are logged to the console only.
#'
#' @param input_folder Folder with `cohort_table_dec27.csv`,
#'   `biller_totals_dec27.csv` and `annual_specialty_volume_with_2024.csv`.
#' @param national_path The saved yearly counts by Medicare specialty,
#'   `tables/earlier_years/urology_shares.csv`, for Figure 4.
#' @param figure_folder Folder for the TIFF files. It is made if missing.
#' @param dots_per_inch Resolution. The journal asks for 800 for line art.
#' @param largest_mb Largest size of one file, in MB. The journal allows 2.
#' @param verbose `TRUE` logs each step to the console.
#'
#' @return The four file paths, invisibly.
#'
#' @examples
#' \dontrun{
#' # Example 1: the usual run, from the study folder
#' make_journal_figures(
#'   input_folder = "inputs",
#'   national_path = "tables/earlier_years/urology_shares.csv",
#'   figure_folder = "figures/journal",
#'   dots_per_inch = 800, largest_mb = 2, verbose = TRUE
#' )
#' #> [13:55:01] Reading inputs/cohort_table_dec27.csv
#' #> [13:55:09] Wrote .../figures/journal/Fig4.tiff (412 KB, 800 dpi)
#'
#' # Example 2: small files for a quick look, without messages
#' figure_paths <- make_journal_figures(
#'   input_folder = "inputs",
#'   national_path = "tables/earlier_years/urology_shares.csv",
#'   figure_folder = tempdir(),
#'   dots_per_inch = 100, largest_mb = 2, verbose = FALSE
#' )
#' basename(figure_paths)
#' #> [1] "Fig1.tiff" "Fig2.tiff" "Fig3.tiff" "Fig4.tiff"
#'
#' # Example 3: a file over the size limit stops the run
#' try(make_journal_figures(
#'   input_folder = "inputs",
#'   national_path = "tables/earlier_years/urology_shares.csv",
#'   figure_folder = tempdir(),
#'   dots_per_inch = 800, largest_mb = 0.001, verbose = FALSE
#' ))
#' #> Error : Stop. Fig1.tiff is 0.40 MB, over the journal's limit of 0.001 MB.
#' }
#' @importFrom assertthat assert_that is.string is.count is.number
#' @importFrom dplyr filter
#' @importFrom ggplot2 ggsave
#' @importFrom purrr imap_chr
#' @importFrom ragg agg_tiff
#' @importFrom readr read_csv
#' @importFrom rlang .data
#' @export
make_journal_figures <- function(input_folder = "inputs",
                                 national_path = file.path(
                                   "tables", "earlier_years",
                                   "urology_shares.csv"
                                 ),
                                 figure_folder = "figures/journal",
                                 dots_per_inch = 800, largest_mb = 2,
                                 verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(assertthat::is.string(input_folder),
                          assertthat::is.string(national_path),
                          assertthat::is.string(figure_folder),
                          assertthat::is.count(dots_per_inch),
                          assertthat::is.number(largest_mb), largest_mb > 0)
  cohort_table <- read_journal_input(input_folder, "cohort_table_dec27.csv",
                                     verbose)
  biller_totals <- read_journal_input(input_folder, "biller_totals_dec27.csv",
                                      verbose)
  main_volume <- read_annual_specialty_volume(
    file.path(input_folder, "annual_specialty_volume_with_2024.csv"), verbose
  ) |>
    dplyr::filter(.data$year <= 2023)
  saved_shares <- read_journal_input(dirname(national_path),
                                     basename(national_path), verbose)
  dir.create(figure_folder, recursive = TRUE, showWarnings = FALSE)
  figure_plans <- list(
    Fig1 = list(plot_cohort_flow(cohort_table, biller_totals, verbose, TRUE),
                7.4, 5.2),
    Fig2 = list(plot_clinical_volume(main_volume, verbose), 6.5, 4.2),
    Fig3 = list(plot_four_group_shift(main_volume, verbose, c("a", "b")),
                7.6, 4),
    Fig4 = list(plot_national_slings(saved_shares, verbose), 6.5, 4)
  )
  figure_paths <- purrr::imap_chr(figure_plans, function(figure_plan, stem) {
    save_journal_tiff(
      figure_plan[[1]], file.path(figure_folder, paste0(stem, ".tiff")),
      figure_plan[[2]], figure_plan[[3]], dots_per_inch, largest_mb, verbose
    )
  }) |>
    unname()
  invisible(figure_paths)
}
