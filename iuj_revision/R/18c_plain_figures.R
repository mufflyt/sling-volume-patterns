# The paper's three figures, worded for a reader who sees only the figures.
# The numbers are those of 18b_four_group_figures.R; only the words changed.

#' @noRd
plain_notes <- c(
  setting = paste(
    "A sling treats urine leakage in women. Medicare is US public insurance,",
    "mainly for people 65 and older."
  ),
  groups = paste(
    "Urogynecologists are board certified in female pelvic surgery.",
    "General urologists and OB/GYNs are not."
  ),
  hidden = paste(
    "Not counted: surgeons with fewer than 11 Medicare sling patients in a",
    "year, whom Medicare hides."
  )
)

#' @noRd
shared_note <- function() paste(plain_notes, collapse = "\n")

#' @noRd
plain_group_names <- c("Urogynecologists,\ntrained in OB/GYN",
                       "Urogynecologists,\ntrained in urology",
                       "General urologists", "General OB/GYNs")

# darker shades of the group colors, so that names can be read on white
#' @noRd
plain_text_colors <- function() {
  stats::setNames(c("#1f6fd0", "#c94a12", "#007d63", "#946400"),
                  four_group_names)
}

#' @noRd
describe_plain_change <- function(annual_volume, verbose = TRUE) {
  check_table(annual_volume, c("year", "specialty", "n_services"),
              c("year", "specialty"), "Yearly volume")
  urology_trained <- c("Urology", "URPS (urology)")
  yearly_change <- annual_volume |>
    dplyr::filter(.data$year %in% c(2013, 2023)) |>
    dplyr::summarise(
      total = sum(.data$n_services),
      urology = sum(.data$n_services[.data$specialty %in% urology_trained]),
      share = 100 * sum(.data$n_services[.data$specialty %in%
                                           urps_specialties]) / .data$total,
      .by = "year"
    ) |>
    dplyr::arrange(.data$year)
  assertthat::assert_that(nrow(yearly_change) == 2,
                          msg = "Stop. 2013 or 2023 is missing.")
  headline <- tibble::tibble(
    first_total = yearly_change$total[1], last_total = yearly_change$total[2],
    fall_pct = 100 * (1 - .data$last_total / .data$first_total),
    urology_part_pct = 100 * (yearly_change$urology[1] -
                                yearly_change$urology[2]) /
      (.data$first_total - .data$last_total),
    first_share = yearly_change$share[1], last_share = yearly_change$share[2],
    all_years_share = 100 * sum(
      annual_volume$n_services[annual_volume$specialty %in% urps_specialties]
    ) / sum(annual_volume$n_services)
  )
  log_table(headline, "Numbers behind the headlines", verbose)
  assertthat::assert_that(
    isTRUE(headline$fall_pct > 15 && headline$urology_part_pct > 90 &&
             abs(headline$last_share - 75) < 1 &&
             abs(headline$all_years_share - 70) < 1),
    msg = "Stop. The data no longer support the headline of a figure."
  )
  headline
}

#' @noRd
build_plain_flow <- function(cohort_table, biller_totals, verbose = TRUE) {
  # the published boxes run every check on the totals
  build_flow_boxes(cohort_table, biller_totals, verbose, TRUE)
  biller_row <- function(wanted_type) {
    dplyr::filter(biller_totals, .data$biller_type == wanted_type)
  }
  organizations <- biller_row("Organization")
  other_clinicians <- biller_row("Other individual clinician")
  included <- biller_row("OB/GYN or urology physician")
  group_boxes <- tibble::tibble(
    specialty_group = c("URPS (OB/GYN)", "URPS (urology)", "Urology",
                        "General OB/GYN", "MIGS"),
    part = "group", x = c(1, 3, 5, 7, 9), y = 1.55, w = 1.88, h = 2.7,
    heading = c("Urogynecologists\ntrained in OB/GYN",
                "Urogynecologists\ntrained in urology",
                "General\nurologists", "General\nOB/GYNs",
                "OB/GYNs in minimally\ninvasive surgery"),
    fill = c("#dbe9fb", "#fde4d8", "#d3f3ec", "#fdefcf", "#eeeeee")
  ) |>
    dplyr::left_join(cohort_table, by = "specialty_group",
                     relationship = "one-to-one") |>
    dplyr::mutate(
      big_text = sprintf("%.1f%%",
                         100 * .data$n_services / sum(.data$n_services)),
      small_text = sprintf(
        "of the sling surgeries\n\n%s surgeries\nby %s surgeons",
        scales::comma(.data$n_services), scales::comma(.data$n_physicians)
      )
    )
  top_boxes <- tibble::tribble(
    ~part, ~x, ~y, ~w, ~h, ~big_text, ~small_text, ~fill,
    "all", 3.4, 9.15, 5.4, 1.15,
    paste(scales::comma(sum(biller_totals$n_services)),
          "Medicare claims for sling surgery"),
    "from every surgeon, clinic and hospital that Medicare lists by name",
    "white",
    "left out", 8.2, 7.75, 3.45, 1.15,
    paste(scales::comma(organizations$n_services), "claims left out"),
    paste("from", organizations$n_billers,
          "surgery centers and hospitals,\nnot from a surgeon"), "#f4f4f4",
    "left out", 8.2, 6.35, 3.45, 1.15,
    paste(scales::comma(other_clinicians$n_services), "claims left out"),
    paste("from", other_clinicians$n_billers,
          "clinicians in other fields,\nsuch as surgical assistants"),
    "#f4f4f4",
    "studied", 3.4, 4.95, 5.4, 1.15,
    paste(scales::comma(included$n_services), "sling surgeries studied"),
    paste("done by", scales::comma(included$n_billers),
          "surgeons (urologists and OB/GYNs)"), "white"
  )
  flow_boxes <- dplyr::bind_rows(top_boxes, dplyr::select(
    group_boxes, "part", "x", "y", "w", "h", "heading", "big_text",
    "small_text", "fill"
  ))
  log_step("Plain flow chart: ", nrow(flow_boxes), " boxes", verbose = verbose)
  flow_boxes
}

#' @noRd
plain_theme <- function() {
  ggplot2::theme(
    text = ggplot2::element_text(family = "Inter", color = ink[["primary"]]),
    plot.title = ggplot2::element_text(size = 13, face = "bold",
                                       lineheight = 1.1),
    plot.subtitle = ggplot2::element_text(
      size = 9.5, color = ink[["secondary"]], lineheight = 1.2,
      margin = ggplot2::margin(t = 4, b = 8)
    ),
    plot.caption = ggplot2::element_text(
      size = 7.8, color = ink[["secondary"]], hjust = 0, lineheight = 1.25,
      margin = ggplot2::margin(t = 8)
    ),
    plot.title.position = "plot", plot.caption.position = "plot",
    plot.margin = ggplot2::margin(10, 12, 8, 12),
    plot.background = ggplot2::element_rect(fill = "white", color = NA)
  )
}

#' @noRd
plain_labels <- function(title, subtitle, caption, show_title) {
  if (show_title) {
    ggplot2::labs(title = title, subtitle = subtitle, caption = caption)
  } else {
    ggplot2::labs(caption = caption)
  }
}

#' @noRd
plot_plain_flow <- function(cohort_table, biller_totals, verbose = TRUE,
                            show_title = TRUE) {
  flow_boxes <- build_plain_flow(cohort_table, biller_totals, verbose)
  group_boxes <- dplyr::filter(flow_boxes, .data$part == "group")
  top_boxes <- dplyr::filter(flow_boxes, .data$part != "group")
  flow_lines <- tibble::tribble(
    ~x, ~y, ~xend, ~yend, ~has_arrow,
    3.4, 8.57, 3.4, 5.55, TRUE, 3.4, 7.75, 6.45, 7.75, TRUE,
    3.4, 6.35, 6.45, 6.35, TRUE, 3.4, 4.37, 3.4, 3.4, FALSE,
    1, 3.4, 9, 3.4, FALSE
  ) |>
    dplyr::bind_rows(tibble::tibble(
      x = group_boxes$x, y = 3.4, xend = group_boxes$x, yend = 2.93,
      has_arrow = TRUE
    ))
  draw_lines <- function(line_rows, arrow_head) {
    ggplot2::geom_segment(
      data = line_rows,
      ggplot2::aes(.data$x, .data$y, xend = .data$xend, yend = .data$yend),
      color = ink[["secondary"]], linewidth = 0.4, arrow = arrow_head
    )
  }
  draw_text <- function(text_rows, column, lift, size, face = "plain") {
    ggplot2::geom_text(
      data = text_rows,
      ggplot2::aes(.data$x, .data$y + lift, label = .data[[column]]),
      size = size, fontface = face, lineheight = 1.05, family = "Inter",
      color = ink[["primary"]]
    )
  }
  log_step("Drawing the plain flow chart", verbose = verbose)
  ggplot2::ggplot() +
    draw_lines(dplyr::filter(flow_lines, !.data$has_arrow), NULL) +
    draw_lines(dplyr::filter(flow_lines, .data$has_arrow), ggplot2::arrow(
      length = grid::unit(1.8, "mm"), type = "closed"
    )) +
    ggplot2::geom_rect(
      data = flow_boxes,
      ggplot2::aes(xmin = .data$x - .data$w / 2, xmax = .data$x + .data$w / 2,
                   ymin = .data$y - .data$h / 2, ymax = .data$y + .data$h / 2,
                   fill = .data$fill),
      color = ink[["secondary"]], linewidth = 0.4
    ) +
    draw_text(top_boxes, "big_text", 0.27, 3.6, "bold") +
    draw_text(top_boxes, "small_text", -0.2, 2.6) +
    draw_text(group_boxes, "heading", 0.92, 2.6, "bold") +
    draw_text(group_boxes, "big_text", 0.2, 5.4, "bold") +
    draw_text(group_boxes, "small_text", -0.68, 2.6) +
    ggplot2::scale_fill_identity() +
    ggplot2::coord_cartesian(xlim = c(0, 10), ylim = c(0.1, 9.8),
                             expand = FALSE) +
    plain_labels(
      "Urogynecologists did 7 of every 10 sling surgeries studied",
      paste("Medicare sling surgeries, 2013 to 2023. Urogynecologists are the",
            "blue and orange boxes."),
      paste0(shared_note(),
             "\nOB/GYN, obstetrician-gynecologist. Groups add up to more than ",
             "1,507 surgeons because 14 changed groups."),
      show_title
    ) +
    ggplot2::theme_void() +
    plain_theme()
}

#' @noRd
place_group_labels <- function(annual_volume, label_kind) {
  assertthat::assert_that(label_kind %in% c("stack", "share", "surgeons"))
  # the least distance between two names, so that none covers another
  least_gap <- c(stack = 1150, share = 8, surgeons = 40)[[label_kind]]
  last_year <- if (label_kind == "stack") {
    label_clinical_groups(annual_volume) |>
      dplyr::filter(.data$year == 2023) |>
      dplyr::arrange(.data$group_label) |>
      dplyr::mutate(height = cumsum(.data$n_services) - .data$n_services / 2,
                    surgeon_group = factor(four_group_names, four_group_names))
  } else {
    build_four_group_series(annual_volume) |>
      dplyr::filter(.data$year == 2023) |>
      dplyr::mutate(height = if (label_kind == "share") .data$share_pct else
        .data$n_surgeons)
  }
  last_year |>
    dplyr::arrange(.data$height, dplyr::desc(.data$surgeon_group)) |>
    dplyr::mutate(
      label_height = purrr::accumulate(
        .data$height, function(below, own) max(own, below + least_gap)
      ),
      # names pushed up by a neighbor slide back down together
      label_height = .data$label_height - dplyr::if_else(
        .data$height < max(.data$height),
        mean((.data$label_height - .data$height)[
          .data$height < max(.data$height)]), 0
      ),
      label_name = plain_group_names[as.integer(.data$surgeon_group)]
    )
}

#' @noRd
plot_plain_volume <- function(
    annual_volume, verbose = TRUE, show_title = TRUE,
    axis_name = "Sling surgeries billed to Medicare each year") {
  headline <- describe_plain_change(annual_volume, verbose)
  end_labels <- place_group_labels(annual_volume, "stack")
  figure <- suppressMessages(
    plot_clinical_volume(annual_volume, verbose) +
      ggplot2::scale_y_continuous(
        labels = scales::comma,
        name = axis_name,
        expand = ggplot2::expansion(mult = c(0, 0.08))
      ) +
      ggplot2::scale_x_continuous(breaks = 2013:2023, name = NULL)
  )
  figure +
    ggplot2::geom_text(
      data = end_labels,
      ggplot2::aes(x = 2023.5, y = .data$label_height,
                   label = .data$label_name, color = .data$surgeon_group),
      hjust = 0, size = 3.2, lineheight = 0.95, fontface = "bold",
      family = "Inter"
    ) +
    ggplot2::scale_color_manual(values = plain_text_colors()) +
    ggplot2::coord_cartesian(xlim = c(2012.6, 2023.4), clip = "off") +
    plain_labels(
      sprintf("Sling surgeries we could count fell %.0f%% from 2013 to 2023",
              headline$fall_pct),
      paste("Almost all of the drop was among surgeons trained in urology",
            "(green and orange)"),
      paste0(shared_note(),
             "\nGeneral OB/GYNs (obstetrician-gynecologists) include the few ",
             "in minimally invasive surgery."),
      show_title
    ) +
    plain_theme() +
    ggplot2::theme(axis.title.y = ggplot2::element_text(size = 10),
                   legend.position = "none",
                   plot.margin = ggplot2::margin(10, 118, 8, 12))
}

#' @noRd
plot_plain_lines <- function(annual_volume, label_kind, title, axis_name,
                             upper_limit, label_format) {
  value_column <- c(share = "share_pct", surgeons = "n_surgeons")[[label_kind]]
  group_series <- build_four_group_series(annual_volume)
  first_year <- dplyr::filter(group_series, .data$year == 2013)
  axis_labels <- function(value) sprintf(label_format, value)
  end_labels <- place_group_labels(annual_volume, label_kind) |>
    dplyr::mutate(end_text = paste(sprintf(label_format, .data$height),
                                   .data$label_name))
  ggplot2::ggplot(group_series,
                  ggplot2::aes(.data$year, .data[[value_column]],
                               color = .data$surgeon_group)) +
    ggplot2::geom_line(linewidth = 1) +
    ggplot2::geom_point(size = 1.8) +
    ggplot2::geom_text(
      data = first_year,
      ggplot2::aes(x = 2012.7, label = sprintf(label_format,
                                               .data[[value_column]])),
      hjust = 1, size = 3, fontface = "bold", family = "Inter"
    ) +
    ggplot2::geom_text(
      data = end_labels,
      ggplot2::aes(x = 2023.3, y = .data$label_height,
                   label = .data$end_text),
      hjust = 0, size = 3, lineheight = 0.95, fontface = "bold",
      family = "Inter"
    ) +
    ggplot2::scale_color_manual(values = plain_text_colors()) +
    ggplot2::scale_x_continuous(breaks = 2013:2023, name = NULL) +
    ggplot2::scale_y_continuous(limits = c(0, upper_limit), expand = c(0, 0),
                                labels = axis_labels, name = axis_name) +
    ggplot2::coord_cartesian(xlim = c(2012.2, 2023), clip = "off") +
    ggplot2::labs(title = title) +
    figure_theme() +
    ggplot2::theme(
      text = ggplot2::element_text(family = "Inter"),
      plot.title = ggplot2::element_text(size = 11, face = "bold"),
      axis.title.y = ggplot2::element_text(size = 10),
      legend.position = "none",
      plot.margin = ggplot2::margin(4, 128, 4, 4)
    )
}

#' @noRd
plot_plain_shift <- function(annual_volume, verbose = TRUE, show_title = TRUE) {
  headline <- describe_plain_change(annual_volume, verbose)
  panels <- patchwork::wrap_plots(
    plot_plain_lines(annual_volume, "share", "A. Who did the sling surgeries?",
                     "Percent of Medicare\nsling surgeries each year", 80,
                     "%.0f%%"),
    plot_plain_lines(annual_volume, "surgeons",
                     "B. How many surgeons did them?",
                     "Number of surgeons doing\nMedicare slings each year", 400,
                     "%.0f"),
    ncol = 1
  )
  note_text <- paste0(shared_note(),
                      " Some may still do a few.",
                      "\nOB/GYN, obstetrician-gynecologist.")
  annotation <- if (show_title) {
    patchwork::plot_annotation(
      title = paste("By 2023, urogynecologists did 3 of every 4 sling",
                    "surgeries we could count"),
      subtitle = sprintf(paste(
        "Urogynecologists' share rose from %.0f%% in 2013 to %.0f%% in 2023",
        "(both kinds together, blue plus orange)"
      ), headline$first_share, headline$last_share),
      caption = note_text, theme = plain_theme()
    )
  } else {
    patchwork::plot_annotation(caption = note_text, theme = plain_theme())
  }
  panels + annotation
}

#' @noRd
build_bar_shares <- function(annual_volume) {
  label_clinical_groups(annual_volume) |>
    dplyr::filter(.data$year %in% c(2013, 2023)) |>
    dplyr::arrange(.data$year, .data$group_label) |>
    dplyr::mutate(
      share_pct = 100 * .data$n_services / sum(.data$n_services),
      height = cumsum(.data$n_services) - .data$n_services / 2,
      surgeon_group = four_group_names, .by = "year"
    )
}

#' @noRd
plot_plain_combined <- function(annual_volume, verbose = TRUE,
                                show_title = TRUE) {
  headline <- describe_plain_change(annual_volume, verbose)
  bar_shares <- build_bar_shares(annual_volume)
  surgeries_panel <- plot_plain_volume(
    annual_volume, verbose, FALSE,
    "Sling surgeries billed\nto Medicare each year"
  ) +
    ggplot2::geom_text(
      data = bar_shares,
      ggplot2::aes(x = .data$year, y = .data$height,
                   label = sprintf("%.0f%%", .data$share_pct)),
      color = ifelse(bar_shares$surgeon_group == four_group_names[1],
                     "white", "#1a1a1a"),
      size = 2.7, fontface = "bold", family = "Inter", inherit.aes = FALSE
    ) +
    ggplot2::labs(title = "A. How many sling surgeries, and who did them?",
                  subtitle = paste("Percents in the bars are each group's",
                                   "share of that year's surgeries"),
                  caption = NULL) +
    ggplot2::theme(
      plot.title = ggplot2::element_text(size = 11, face = "bold"),
      plot.subtitle = ggplot2::element_text(size = 9.5),
      plot.margin = ggplot2::margin(4, 128, 4, 4)
    )
  surgeons_panel <- plot_plain_lines(
    annual_volume, "surgeons", "B. How many surgeons did them?",
    "Number of surgeons doing\nMedicare slings each year", 400, "%.0f"
  ) +
    ggplot2::theme(plot.title.position = "plot")
  note_text <- paste0(shared_note(), " Some may still do a few.",
                      "\nGeneral OB/GYNs (obstetrician-gynecologists) in A ",
                      "include the few in minimally invasive surgery.")
  annotation <- if (show_title) {
    patchwork::plot_annotation(
      title = sprintf(paste("Urogynecologists did %.0f%% of sling surgeries",
                            "in 2013 and %.0f%% in 2023"),
                      headline$first_share, headline$last_share),
      subtitle = sprintf(paste(
        "Surgeries we could count fell %.0f%%, almost all among surgeons",
        "trained in urology (green, orange)"
      ), headline$fall_pct),
      caption = note_text, theme = plain_theme()
    )
  } else {
    patchwork::plot_annotation(caption = note_text, theme = plain_theme())
  }
  patchwork::wrap_plots(surgeries_panel, surgeons_panel, ncol = 1,
                        heights = c(1.15, 1)) + annotation
}

#' Draw the paper's two figures so that each explains itself
#'
#' Draws the flow chart, and one figure with the yearly surgeries above the
#' yearly number of surgeons. Each has a headline, a unit beside every number
#' and a short note on what Medicare hides. It reads saved group totals only
#' and changes no number.
#'
#' @param input_folder Folder with `cohort_table_dec27.csv`,
#'   `biller_totals_dec27.csv` and `annual_specialty_volume_dec27.csv`.
#' @param figure_folder Folder for the figures. It is made if missing.
#' @param show_title `TRUE` puts the headline on the figure. `FALSE` leaves it
#'   off, for a journal that wants titles in the legend only.
#' @param verbose `TRUE` logs inputs, checks and file paths to the console.
#'
#' @return The four file paths, invisibly.
#'
#' @importFrom assertthat assert_that is.string is.flag
#' @importFrom dplyr filter mutate summarise bind_rows left_join select arrange
#' @importFrom ggplot2 ggplot aes geom_rect geom_segment geom_text labs theme
#' @importFrom patchwork wrap_plots plot_annotation
#' @importFrom purrr imap
#' @importFrom readr read_csv
#' @importFrom scales comma
#' @importFrom tibble tibble tribble
#'
#' @examples
#' \dontrun{
#' # Example 1: the usual run, from the study folder
#' make_plain_figures(
#'   input_folder = "inputs", figure_folder = "figures/version_12",
#'   show_title = TRUE, verbose = TRUE
#' )
#' #> [17:40:01] Reading inputs/cohort_table_dec27.csv
#' #> [17:40:03] Wrote .../version_12/figure_1_flow.png
#'
#' # Example 2: without headlines, for a journal that wants none
#' make_plain_figures(
#'   input_folder = "inputs", figure_folder = "figures/no_titles",
#'   show_title = FALSE, verbose = TRUE
#' )
#' #> [17:41:03] Wrote .../no_titles/figure_1_flow.png
#'
#' # Example 3: quietly, and count the files
#' figure_paths <- make_plain_figures(
#'   input_folder = "inputs", figure_folder = tempdir(),
#'   show_title = TRUE, verbose = FALSE
#' )
#' length(figure_paths)
#' #> [1] 6
#' }
#' @export
make_plain_figures <- function(input_folder = "inputs",
                               figure_folder = "figures/version_12",
                               show_title = TRUE, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(assertthat::is.string(input_folder),
                          assertthat::is.string(figure_folder),
                          assertthat::is.flag(show_title))
  read_saved <- function(file_name) {
    file_path <- file.path(input_folder, file_name)
    assertthat::assert_that(file.exists(file_path),
                            msg = paste("Missing file:", file_path))
    log_step("Reading ", file_path, verbose = verbose)
    readr::read_csv(file_path, show_col_types = FALSE)
  }
  cohort_table <- read_saved("cohort_table_dec27.csv")
  biller_totals <- read_saved("biller_totals_dec27.csv")
  annual_volume <- read_annual_specialty_volume(
    file.path(input_folder, "annual_specialty_volume_dec27.csv"), verbose
  )
  dir.create(figure_folder, recursive = TRUE, showWarnings = FALSE)
  figure_list <- list(
    figure_1_flow = list(plot_plain_flow(cohort_table, biller_totals, verbose,
                                         show_title), 7.4, 6.6),
    figure_2_surgeries_and_surgeons = list(
      plot_plain_combined(annual_volume, verbose, show_title), 7.4, 7.8
    )
  )
  figure_paths <- purrr::imap(figure_list, function(figure_plan, file_stem) {
    save_showcase(figure_plan[[1]], file_stem, figure_folder, figure_plan[[2]],
                  figure_plan[[3]], verbose)
  }) |>
    unlist(use.names = FALSE)
  invisible(figure_paths)
}
