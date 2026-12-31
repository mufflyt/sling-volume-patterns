# The supplement's two charts, worded so that each explains itself.

#' @noRd
describe_plain_spread <- function(annual_concentration, verbose = FALSE) {
  yearly <- dplyr::arrange(annual_concentration, .data$year)
  spread_values <- tibble::tibble(
    first_gini = dplyr::first(yearly$gini),
    last_gini = dplyr::last(yearly$gini),
    first_effective = 10000 / dplyr::first(yearly$hhi),
    last_effective = 10000 / dplyr::last(yearly$hhi)
  )
  # the headline says "as evenly", so the data must still support it
  assertthat::assert_that(
    abs(spread_values$first_gini - spread_values$last_gini) < 0.02,
    msg = "The Gini coefficient changed, so the headline needs new words"
  )
  log_table(spread_values, "Numbers behind the headlines", verbose)
  spread_values
}

#' @noRd
place_gini_labels <- function(annual_concentration, group_gini) {
  group_ends <- group_gini |>
    dplyr::filter(.data$year == max(.data$year)) |>
    dplyr::mutate(surgeon_group = name_four_groups(.data$specialty)) |>
    dplyr::filter(.data$surgeon_group %in% four_group_names) |>
    dplyr::select("surgeon_group", "gini")
  all_end <- annual_concentration |>
    dplyr::filter(.data$year == max(.data$year)) |>
    dplyr::transmute(surgeon_group = "All surgeons", gini = .data$gini)
  one_line_names <- c(stringr::str_replace(plain_group_names, "\\n", " "),
                      "All surgeons together")
  dplyr::bind_rows(group_ends, all_end) |>
    dplyr::arrange(.data$gini) |>
    dplyr::mutate(
      label_height = purrr::accumulate(
        .data$gini, function(below, own) max(own, below + 0.042)
      ),
      label_height = .data$label_height -
        mean(.data$label_height - .data$gini),
      label_name = one_line_names[match(.data$surgeon_group,
                                        c(four_group_names, "All surgeons"))]
    )
}

#' @noRd
plain_panel_theme <- function(right_margin) {
  ggplot2::theme(
    text = ggplot2::element_text(family = "Inter"),
    plot.title = ggplot2::element_text(size = 11, face = "bold"),
    plot.title.position = "plot",
    plot.subtitle = ggplot2::element_text(size = 9.5, color = "#666666"),
    axis.title.y = ggplot2::element_text(size = 10),
    legend.position = "none",
    plot.margin = ggplot2::margin(4, right_margin, 6, 4)
  )
}

#' @noRd
plot_plain_spread <- function(annual_concentration, group_gini, verbose = TRUE,
                              show_title = TRUE) {
  spread_values <- describe_plain_spread(annual_concentration, verbose)
  gini_labels <- place_gini_labels(annual_concentration, group_gini)
  spread_colors <- c(plain_text_colors(), "All surgeons" = "#1a1a1a")
  group_lines <- group_gini |>
    dplyr::mutate(surgeon_group = name_four_groups(.data$specialty)) |>
    dplyr::filter(.data$surgeon_group %in% four_group_names)
  gini_panel <- ggplot2::ggplot(group_lines,
                                ggplot2::aes(.data$year, .data$gini,
                                             color = .data$surgeon_group)) +
    ggplot2::geom_line(linewidth = 0.7) +
    ggplot2::geom_line(
      data = dplyr::mutate(annual_concentration,
                           surgeon_group = "All surgeons"), linewidth = 1.6
    ) +
    ggplot2::geom_text(
      data = gini_labels,
      ggplot2::aes(x = 2023.2, y = .data$label_height,
                   label = .data$label_name),
      hjust = 0, size = 3, fontface = "bold", family = "Inter"
    ) +
    ggplot2::scale_color_manual(values = spread_colors) +
    ggplot2::scale_x_continuous(breaks = 2013:2023, name = NULL) +
    ggplot2::scale_y_continuous(
      limits = c(0, 0.5), expand = c(0, 0),
      name = "How unevenly slings are shared\n(0 = all equal, 1 = one has all)"
    ) +
    ggplot2::coord_cartesian(xlim = c(2012.6, 2023), clip = "off") +
    ggplot2::labs(
      title = "A. How unevenly were the slings shared? No clear change",
      subtitle = "Gini coefficient of sling surgeries per surgeon each year"
    ) +
    figure_theme() +
    plain_panel_theme(196)
  pool_values <- dplyr::mutate(annual_concentration,
                               equal_sharers = 10000 / .data$hhi)
  pool_panel <- ggplot2::ggplot(pool_values,
                                ggplot2::aes(.data$year,
                                             .data$equal_sharers)) +
    ggplot2::geom_line(color = "#1a1a1a", linewidth = 1) +
    ggplot2::geom_point(color = "#1a1a1a", size = 1.8) +
    ggplot2::geom_text(
      data = dplyr::filter(pool_values, .data$year %in% c(2013, 2023)),
      ggplot2::aes(label = sprintf("%.0f", .data$equal_sharers)),
      vjust = -1, size = 3.2, fontface = "bold", family = "Inter"
    ) +
    ggplot2::scale_x_continuous(breaks = 2013:2023, name = NULL) +
    ggplot2::scale_y_continuous(
      limits = c(0, 700), expand = c(0, 0),
      name = "Number of surgeons, if\nall were equally busy"
    ) +
    ggplot2::coord_cartesian(xlim = c(2012.6, 2023), clip = "off") +
    ggplot2::labs(
      title = "B. How many surgeons shared them? Fewer",
      subtitle = paste("Counts them as if every surgeon were equally busy",
                       "(effective number of surgeons)")
    ) +
    figure_theme() +
    plain_panel_theme(196)
  annotation <- if (show_title) {
    patchwork::plot_annotation(
      title = "Fewer surgeons did slings, but shared them about as evenly",
      subtitle = "Medicare sling surgeries we could count, 2013 to 2023",
      caption = shared_note(), theme = plain_theme()
    )
  } else {
    patchwork::plot_annotation(caption = shared_note(), theme = plain_theme())
  }
  patchwork::wrap_plots(gini_panel, pool_panel, ncol = 1,
                        heights = c(1.25, 1)) + annotation
}

#' @noRd
plot_plain_coverage <- function(ascertainment, verbose = TRUE,
                                show_title = TRUE) {
  coverage <- dplyr::mutate(
    ascertainment, added_later = .data$year > 2023,
    share_label = sprintf("%.0f%%", .data$pct_national_services)
  )
  main_years <- dplyr::filter(coverage, !.data$added_later)
  overall_share <- 100 * sum(main_years$cohort_services) /
    sum(main_years$national_services)
  log_step("Coverage figure: ", nrow(coverage), " years, ",
           sprintf("%.1f%%", overall_share), " overall", verbose = verbose)
  ggplot2::ggplot(coverage, ggplot2::aes(.data$year,
                                         .data$pct_national_services)) +
    ggplot2::geom_col(ggplot2::aes(fill = .data$added_later), width = 0.7) +
    ggplot2::geom_text(ggplot2::aes(label = .data$share_label), vjust = -0.6,
                       size = 3.2, fontface = "bold", family = "Inter") +
    ggplot2::annotate("text", x = 2024, y = 58, label = "Added\nlater",
                      size = 3, lineheight = 0.95, color = "#666666",
                      family = "Inter") +
    ggplot2::scale_fill_manual(values = c("FALSE" = "#257de0",
                                          "TRUE" = "#a9a9a9")) +
    ggplot2::scale_x_continuous(breaks = 2013:2024, name = NULL) +
    ggplot2::scale_y_continuous(
      limits = c(0, 100), expand = c(0, 0),
      labels = function(share) paste0(share, "%"),
      name = "Percent of all Medicare\nsling surgeries that we counted"
    ) +
    figure_theme() +
    plain_labels(
      sprintf("This study counts %.0f%% of all Medicare sling surgeries",
              overall_share),
      "Most of the rest have no surgeon named, so we can't tell who did them",
      paste0("A sling treats urine leakage in women. Medicare is US public ",
             "insurance, mainly for people 65 and older.\nMedicare names a ",
             "surgeon only with 11 or more sling patients in the year. The ",
             "headline covers 2013 to 2023."),
      show_title
    ) +
    plain_theme() +
    ggplot2::theme(axis.title.y = ggplot2::element_text(size = 10),
                   legend.position = "none")
}

#' Draw the supplement's two charts so that each explains itself
#'
#' Draws how evenly surgeons shared the slings, and how much of all Medicare
#' sling surgery the study counts. It reads saved group totals only.
#'
#' @param input_folder Folder with `annual_concentration_dec27.csv` and
#'   `annual_gini_by_group_dec27.csv`.
#' @param table_folder Folder with `table_s1_ascertainment_by_year.csv`.
#' @param figure_folder Folder for the figures. It is made if missing.
#' @param show_title `TRUE` puts the headline on the figure, `FALSE` leaves it
#'   off.
#' @param verbose `TRUE` logs inputs, checks and file paths to the console.
#'
#' @return The four file paths, invisibly.
#'
#' @importFrom assertthat assert_that is.string is.flag
#' @importFrom dplyr filter mutate transmute bind_rows select arrange
#' @importFrom ggplot2 ggplot aes geom_line geom_col geom_text labs theme
#' @importFrom patchwork wrap_plots plot_annotation
#' @importFrom purrr imap accumulate
#' @importFrom readr read_csv
#'
#' @examples
#' \dontrun{
#' # Example 1: the usual run, from the study folder
#' make_plain_supplement_figures(
#'   input_folder = "inputs", table_folder = "tables",
#'   figure_folder = "figures/version_13", show_title = TRUE, verbose = TRUE
#' )
#' #> [18:10:03] Wrote .../version_13/appendix_7_sharing.png
#'
#' # Example 2: without headlines
#' make_plain_supplement_figures(
#'   input_folder = "inputs", table_folder = "tables",
#'   figure_folder = "figures/no_titles", show_title = FALSE, verbose = TRUE
#' )
#' #> [18:11:03] Wrote .../no_titles/appendix_7_sharing.png
#'
#' # Example 3: quietly, and count the files
#' figure_paths <- make_plain_supplement_figures(
#'   input_folder = "inputs", table_folder = "tables",
#'   figure_folder = tempdir(), show_title = TRUE, verbose = FALSE
#' )
#' length(figure_paths)
#' #> [1] 4
#' }
#'
#' @export
make_plain_supplement_figures <- function(input_folder = "inputs",
                                          table_folder = "tables",
                                          figure_folder = "figures/version_13",
                                          show_title = TRUE, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(assertthat::is.string(input_folder),
                          assertthat::is.string(table_folder),
                          assertthat::is.string(figure_folder),
                          assertthat::is.flag(show_title))
  read_saved <- function(folder, file_name) {
    file_path <- file.path(folder, file_name)
    assertthat::assert_that(file.exists(file_path),
                            msg = paste("Missing file:", file_path))
    log_step("Reading ", file_path, verbose = verbose)
    readr::read_csv(file_path, show_col_types = FALSE)
  }
  annual_concentration <- read_annual_concentration(
    file.path(input_folder, "annual_concentration_dec27.csv"), verbose
  )
  group_gini <- read_saved(input_folder, "annual_gini_by_group_dec27.csv")
  ascertainment <- read_saved(table_folder,
                              "table_s1_ascertainment_by_year.csv")
  dir.create(figure_folder, recursive = TRUE, showWarnings = FALSE)
  figure_list <- list(
    appendix_7_sharing = list(plot_plain_spread(
      annual_concentration, group_gini, verbose, show_title
    ), 7.4, 7.2),
    appendix_13_coverage = list(
      plot_plain_coverage(ascertainment, verbose, show_title), 7.4, 4.6
    )
  )
  figure_paths <- purrr::imap(figure_list, function(figure_plan, file_stem) {
    save_showcase(figure_plan[[1]], file_stem, figure_folder, figure_plan[[2]],
                  figure_plan[[3]], verbose)
  }) |>
    unlist(use.names = FALSE)
  invisible(figure_paths)
}
