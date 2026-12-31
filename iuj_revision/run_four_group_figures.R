# Draws the paper's figures and the five extra ones for four surgeon groups.
# From this folder: Rscript run_four_group_figures.R
# Reads saved group totals only and writes to figures/four_groups.
purrr::walk(list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE), source)
make_four_group_figures()
