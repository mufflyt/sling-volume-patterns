# Written before R/18d_journal_figures.R. IUJ asks for separate TIFF files,
# RGB, 800 dpi for line art, 2 MB at most, and small panel letters.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)
input_folder <- testthat::test_path("..", "..", "inputs")
national_path <- testthat::test_path("..", "..", "tables", "earlier_years",
                                     "urology_shares.csv")
yearly_volume <- read_annual_specialty_volume(
  file.path(input_folder, "annual_specialty_volume_dec27.csv"), FALSE
)
panel_titles <- function(joined_figure) {
  c(joined_figure[[1]]$labels$title, joined_figure[[2]]$labels$title)
}
read_tiff_facts <- function(figure_path) {
  magick::image_info(magick::image_read(figure_path))
}

testthat::test_that("panel letters are capitals unless small ones are asked", {
  usual <- plot_four_group_shift(yearly_volume, FALSE)
  small <- plot_four_group_shift(yearly_volume, FALSE, c("a", "b"))
  testthat::expect_equal(panel_titles(usual),
                         c("A. Who performed the slings",
                           "B. How many surgeons were observed"))
  testthat::expect_equal(panel_titles(small),
                         c("a. Who performed the slings",
                           "b. How many surgeons were observed"))
})

testthat::test_that("the four files meet the journal's rules", {
  figure_folder <- withr::local_tempdir()
  figure_paths <- make_journal_figures(input_folder, national_path,
                                       figure_folder, 800, 2, FALSE)
  testthat::expect_equal(basename(figure_paths),
                         c("Fig1.tiff", "Fig2.tiff", "Fig3.tiff", "Fig4.tiff"))
  testthat::expect_true(all(file.size(figure_paths) <= 2 * 1024^2))
  facts <- purrr::map_dfr(figure_paths, read_tiff_facts)
  testthat::expect_equal(facts$width, c(7.4, 6.5, 7.6, 6.5) * 800)
  testthat::expect_equal(facts$height, c(5.2, 4.2, 4, 4) * 800)
  testthat::expect_true(all(facts$colorspace == "sRGB"))
  testthat::expect_false(any(facts$matte))
})

testthat::test_that("a file over the limit or a missing input stops the run", {
  figure_folder <- withr::local_tempdir()
  testthat::expect_error(
    make_journal_figures(input_folder, national_path, figure_folder, 100, 0.001,
                         FALSE),
    "over the journal's limit"
  )
  testthat::expect_error(
    make_journal_figures(tempfile(), national_path, figure_folder, 100, 2,
                         FALSE),
    "Missing file"
  )
})
