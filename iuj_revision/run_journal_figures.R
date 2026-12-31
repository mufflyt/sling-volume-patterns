# Writes the paper's four figures as the journal's separate TIFF files.
# From this folder: Rscript run_journal_figures.R
# Reads saved group totals only and writes to figures/journal.
purrr::walk(list.files("R", pattern = "^[01].*\\.R$", full.names = TRUE), source)
make_journal_figures()
