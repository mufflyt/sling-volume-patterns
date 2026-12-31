# Draws the five extra figures from saved totals.
# From this folder: Rscript run_showcase_figures.R
purrr::walk(list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE), source)
make_showcase_figures()
