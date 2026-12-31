# Draws the paper's two figures, worded so that each explains itself.
# From this folder: Rscript run_plain_figures.R
# Reads saved group totals only and writes to figures/version_12.
purrr::walk(list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE), source)
make_plain_figures()
