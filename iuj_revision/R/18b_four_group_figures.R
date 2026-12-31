# The paper's figures and the five extra ones, drawn for four surgeon groups.
# Colors, names and the order of groups are the same in every figure.

#' @noRd
four_group_lines <- function(group_series, value_column, axis_name,
                             upper_limit, title, label_format, label_nudge,
                             extra_series = NULL) {
  end_rows <- group_series |>
    dplyr::filter(.data$year %in% c(2013, 2023)) |>
    dplyr::left_join(label_nudge, by = c("surgeon_group", "year"),
                     relationship = "one-to-one") |>
    dplyr::mutate(nudge = dplyr::coalesce(.data$nudge, 0))
  series_plot <- ggplot2::ggplot(
    group_series, ggplot2::aes(.data$year, .data[[value_column]])
  )
  if (!is.null(extra_series)) {
    series_plot <- series_plot +
      ggplot2::geom_line(data = extra_series, color = ink[["secondary"]],
                         linewidth = 0.6, linetype = "22") +
      ggplot2::geom_text(
        data = dplyr::filter(extra_series, .data$year %in% c(2013, 2023)),
        ggplot2::aes(x = .data$year + ifelse(.data$year == 2013, -0.3, 0.3),
                     label = sprintf(label_format, .data[[value_column]]),
                     hjust = ifelse(.data$year == 2013, 1, 0)),
        size = 2.8, color = ink[["secondary"]]
      ) +
      ggplot2::annotate("text", x = 2016.5, y = 81, size = 2.8,
                        color = ink[["secondary"]],
                        label = "All urogynecologists")
  }
  series_plot +
    ggplot2::geom_line(ggplot2::aes(color = .data$surgeon_group),
                       linewidth = 0.8) +
    ggplot2::geom_point(ggplot2::aes(color = .data$surgeon_group), size = 1.7) +
    ggplot2::geom_text(
      data = end_rows,
      ggplot2::aes(x = .data$year + ifelse(.data$year == 2013, -0.3, 0.3),
                   y = .data[[value_column]] + .data$nudge,
                   label = sprintf(label_format, .data[[value_column]]),
                   hjust = ifelse(.data$year == 2013, 1, 0)),
      size = 2.8, color = ink[["primary"]]
    ) +
    ggplot2::scale_color_manual(values = four_group_colors,
                                breaks = four_group_names) +
    ggplot2::scale_x_continuous(breaks = seq(2013, 2023, 2), name = NULL,
                                expand = ggplot2::expansion(add = 2)) +
    ggplot2::scale_y_continuous(limits = c(0, upper_limit), expand = c(0, 0),
                                name = axis_name) +
    ggplot2::labs(title = title) +
    ggplot2::guides(color = ggplot2::guide_legend(nrow = 2, byrow = TRUE)) +
    figure_theme() +
    ggplot2::theme(plot.title = ggplot2::element_text(size = 10,
                                                      face = "bold"))
}

#' @noRd
build_four_group_series <- function(annual_volume) {
  annual_volume |>
    dplyr::mutate(share_pct = 100 * .data$n_services / sum(.data$n_services),
                  .by = "year") |>
    dplyr::filter(.data$specialty %in% four_group_specialties) |>
    dplyr::mutate(surgeon_group = factor(name_four_groups(.data$specialty),
                                         four_group_names))
}

#' @noRd
nudge_surgeon_labels <- function() {
  tibble::tribble(
    ~surgeon_group, ~year, ~nudge,
    "Urogynecologists, urology-trained", 2023, -8,
    "General urologists", 2023, 9
  ) |>
    dplyr::mutate(surgeon_group = factor(.data$surgeon_group,
                                         four_group_names))
}

#' @noRd
plot_four_group_shift <- function(annual_volume, verbose = TRUE,
                                  panel_letters = c("A", "B")) {
  assertthat::assert_that(is.character(panel_letters),
                          length(panel_letters) == 2)
  group_series <- build_four_group_series(annual_volume)
  both_boards <- group_series |>
    dplyr::filter(.data$specialty %in% urps_specialties) |>
    dplyr::summarise(share_pct = sum(.data$share_pct), .by = "year")
  log_table(dplyr::filter(group_series, .data$year %in% c(2013, 2023)),
            "Four-group shift figure", verbose)
  share_nudge <- tibble::tribble(
    ~surgeon_group, ~year, ~nudge,
    "General urologists", 2023, 1.8, "Urogynecologists, urology-trained", 2023,
    -1.8
  ) |>
    dplyr::mutate(surgeon_group = factor(.data$surgeon_group,
                                         four_group_names))
  patchwork::wrap_plots(
    four_group_lines(group_series, "share_pct", "Percent of observed services",
                     100, paste0(panel_letters[1], ". Who performed the slings"),
                     "%.1f%%", share_nudge,
                     both_boards),
    four_group_lines(group_series, "n_surgeons", "Observed surgeons", 400,
                     paste0(panel_letters[2],
                            ". How many surgeons were observed"), "%.0f",
                     nudge_surgeon_labels()),
    nrow = 1, guides = "collect"
  ) &
    ggplot2::theme(legend.position = "top")
}

#' @noRd
plot_group_concentration <- function(annual_volume, annual_concentration,
                                     group_gini, verbose = TRUE) {
  group_series <- build_four_group_series(annual_volume)
  gini_series <- dplyr::mutate(
    group_gini, surgeon_group = factor(name_four_groups(.data$specialty),
                                       four_group_names)
  )
  log_step("Concentration figure: ", nrow(gini_series), " group values",
           verbose = verbose)
  surgeon_panel <- four_group_lines(
    group_series, "n_surgeons", "Observed surgeons", 400, "A. Surgeons",
    "%.0f", nudge_surgeon_labels()
  )
  gini_panel <- ggplot2::ggplot(gini_series,
                                ggplot2::aes(.data$year, .data$gini)) +
    ggplot2::geom_line(ggplot2::aes(color = .data$surgeon_group),
                       linewidth = 0.6) +
    ggplot2::geom_line(data = annual_concentration, color = ink[["primary"]],
                       linewidth = 0.9, linetype = "22") +
    ggplot2::annotate("text", x = 2018, y = 0.33, size = 2.8,
                      color = ink[["primary"]], label = "All surgeons (dashed)") +
    ggplot2::scale_color_manual(values = four_group_colors,
                                breaks = four_group_names, guide = "none") +
    year_axis() +
    ggplot2::scale_y_continuous(limits = c(0, 0.5), expand = c(0, 0),
                                name = "Annual Gini coefficient") +
    ggplot2::labs(title = "B. Relative inequality") +
    figure_theme()
  pool_panel <- ggplot2::ggplot(
    annual_concentration, ggplot2::aes(.data$year, .data$effective_surgeons)
  ) +
    ggplot2::geom_line(color = ink[["primary"]], linewidth = 0.8) +
    ggplot2::geom_point(color = ink[["primary"]], size = 1.7) +
    year_axis() +
    ggplot2::scale_y_continuous(limits = c(0, 620), expand = c(0, 0),
                                name = "Effective number of surgeons") +
    ggplot2::labs(title = "C. Absolute concentration") +
    figure_theme()
  patchwork::wrap_plots(surgeon_panel, gini_panel, pool_panel, nrow = 1,
                        guides = "collect") &
    ggplot2::theme(legend.position = "top", plot.title = ggplot2::element_text(
      size = 10, face = "bold"
    ))
}

#' @noRd
four_group_legend <- function() {
  ggplot2::guides(
    color = ggplot2::guide_legend(nrow = 2, byrow = TRUE),
    fill = ggplot2::guide_legend(nrow = 2, byrow = TRUE)
  )
}

#' @noRd
wrap_group_names <- function(surgeon_group) {
  stringr::str_replace(surgeon_group, "(, |(?<=General) )", ",\n") |>
    stringr::str_replace("^General,\n", "General\n")
}

#' @noRd
build_four_group_dots <- function(followup_counts, n_columns = 13,
                                  verbose = TRUE) {
  check_table(followup_counts,
              c("surgeon_group", "n_physicians", "n_visible", "n_not_visible"),
              "surgeon_group", "Follow-up counts")
  stop_if_small(c(followup_counts$n_visible, followup_counts$n_not_visible),
                "The follow-up counts")
  surgeon_dots <- followup_counts |>
    tidyr::pivot_longer(c("n_visible", "n_not_visible"), names_to = "status",
                        values_to = "n_surgeons") |>
    dplyr::mutate(observed_again = .data$status == "n_visible",
                  surgeon_group = factor(.data$surgeon_group,
                                         four_group_names)) |>
    tidyr::uncount(.data$n_surgeons) |>
    dplyr::mutate(dot_number = dplyr::row_number() - 1,
                  dot_column = .data$dot_number %% n_columns,
                  dot_row = .data$dot_number %/% n_columns,
                  .by = "surgeon_group")
  log_step("Dots: ", nrow(surgeon_dots), " surgeons in ",
           dplyr::n_distinct(surgeon_dots$surgeon_group), " groups",
           verbose = verbose)
  surgeon_dots
}

#' @noRd
plot_four_group_dots <- function(followup_counts, verbose = TRUE) {
  surgeon_dots <- build_four_group_dots(followup_counts, verbose = verbose)
  headline_numbers <- followup_counts |>
    dplyr::mutate(
      small_text = sprintf("%s\n%d of %d", wrap_group_names(
        .data$surgeon_group
      ), as.integer(.data$n_visible), as.integer(.data$n_physicians)),
      big_number = sprintf("%.1f%%", .data$pct_visible),
      surgeon_group = factor(.data$surgeon_group, four_group_names)
    )
  ggplot2::ggplot(surgeon_dots,
                  ggplot2::aes(.data$dot_column, .data$dot_row)) +
    ggplot2::geom_point(
      ggplot2::aes(color = .data$surgeon_group,
                   alpha = .data$observed_again), size = 1.35
    ) +
    ggplot2::geom_text(
      data = headline_numbers,
      ggplot2::aes(-0.5, -8, label = .data$big_number), hjust = 0,
      size = 6.4, fontface = "bold", family = "Inter", color = ink[["primary"]]
    ) +
    ggplot2::geom_text(
      data = headline_numbers,
      ggplot2::aes(-0.5, -3.7, label = .data$small_text), hjust = 0,
      size = 2.55, lineheight = 1.05, family = "Inter",
      color = ink[["secondary"]]
    ) +
    ggplot2::facet_wrap(ggplot2::vars(.data$surgeon_group), nrow = 1) +
    ggplot2::scale_color_manual(values = four_group_colors) +
    ggplot2::scale_alpha_manual(values = c(`TRUE` = 1, `FALSE` = 0.28)) +
    ggplot2::scale_y_reverse(limits = c(27.5, -9.5),
                             expand = ggplot2::expansion(0)) +
    ggplot2::coord_fixed(clip = "off") +
    ggplot2::labs(
      x = NULL, y = NULL,
      title = "Who still had slings in Medicare\nnine years later?",
      subtitle = paste0(
        "Each dot is one of the 842 surgeons observed in 2013 or 2014.\n",
        "Dark: slings observed again in 2022 or 2023. Pale: not observed."
      ),
      caption = paste0(
        "Exploratory. Not observed is not the same as stopped: Medicare hides\n",
        "surgeons who treat fewer than 11 sling patients in a year."
      )
    ) +
    showcase_theme() +
    ggplot2::theme(
      axis.text = ggplot2::element_blank(),
      axis.title = ggplot2::element_blank(),
      panel.grid.major = ggplot2::element_blank(),
      strip.text = ggplot2::element_blank(),
      panel.spacing = grid::unit(4, "mm")
    )
}

#' @noRd
build_four_group_iceberg <- function(volume_by_year, national_by_year,
                                     verbose = TRUE) {
  check_table(national_by_year, c("year", "national_services"), "year",
              "National totals")
  observed_parts <- volume_by_year |>
    dplyr::mutate(part = ifelse(
      .data$specialty == "MIGS", four_group_names[4],
      name_four_groups(.data$specialty)
    )) |>
    dplyr::summarise(n_services = sum(.data$n_services),
                     .by = c("year", "part")) |>
    dplyr::arrange(.data$year, match(.data$part, four_group_names)) |>
    dplyr::mutate(high = cumsum(.data$n_services),
                  low = .data$high - .data$n_services, .by = "year")
  hidden_part <- observed_parts |>
    dplyr::summarise(n_observed = sum(.data$n_services), .by = "year") |>
    dplyr::inner_join(national_by_year, by = "year",
                      relationship = "one-to-one") |>
    dplyr::transmute(.data$year, part = "Not observed",
                     n_services = .data$national_services - .data$n_observed,
                     high = 0, low = -.data$n_services)
  assertthat::assert_that(all(hidden_part$n_services > 0),
                          msg = "Stop. More observed than national services.")
  iceberg_parts <- dplyr::bind_rows(observed_parts, hidden_part)
  log_table(dplyr::filter(iceberg_parts, .data$year %in% c(2013, 2023)),
            "Shown and left out, first and last years", verbose)
  iceberg_parts
}

#' @noRd
plot_four_group_iceberg <- function(volume_by_year, national_by_year,
                                    verbose = TRUE) {
  iceberg_parts <- build_four_group_iceberg(volume_by_year, national_by_year,
                                            verbose) |>
    dplyr::mutate(part = factor(.data$part,
                                c(four_group_names, "Not observed")))
  draw_years <- function(year_rows, alpha) {
    ggplot2::geom_ribbon(
      data = year_rows,
      ggplot2::aes(ymin = .data$low, ymax = .data$high, fill = .data$part),
      alpha = alpha, color = "white", linewidth = 0.45
    )
  }
  ggplot2::ggplot(iceberg_parts, ggplot2::aes(.data$year)) +
    draw_years(dplyr::filter(iceberg_parts, .data$year <= 2023), 1) +
    draw_years(dplyr::filter(iceberg_parts, .data$year >= 2023), 0.45) +
    ggplot2::geom_hline(yintercept = 0, color = "white", linewidth = 1.4) +
    ggplot2::annotate("text", x = 2018, y = -7600, color = "white", size = 4,
                      family = "Inter", fontface = "bold",
                      label = "Not observed") +
    ggplot2::annotate("text", x = 2018, y = -9400, color = "white", size = 3.1,
                      family = "Inter", lineheight = 1.05, vjust = 1,
                      label = paste0("mostly surgeons with fewer than\n",
                                     "11 patients, whom Medicare hides")) +
    ggplot2::scale_fill_manual(
      values = c(four_group_colors, "Not observed" = "#0e3d7e"),
      breaks = four_group_names,
      labels = c(four_group_names[1:3], paste0(four_group_names[4], "*"))
    ) +
    four_group_legend() +
    ggplot2::scale_x_continuous(
      breaks = c(2013, 2015, 2017, 2019, 2021, 2024), name = NULL,
      expand = ggplot2::expansion(mult = 0.01)
    ) +
    ggplot2::scale_y_continuous(
      breaks = seq(-20000, 10000, 10000),
      labels = function(height) scales::comma(abs(height)),
      name = "Medicare sling services a year"
    ) +
    ggplot2::labs(
      title = "What Medicare\u2019s files show,\nand what they leave out",
      subtitle = paste0(
        "National sling services, 2013 to 2023. We could link 42.8% to a study\n",
        "surgeon (above the line). The other 57.2% (below) we could not."
      ),
      caption = paste0(
        "Below the line, 6.9% of all services came from surgery centers, hospitals\n",
        "and other clinicians. Faded: 2024, added after the main analysis.\n",
        "*Includes the few with a minimally invasive surgery designation."
      )
    ) +
    showcase_theme() +
    ggplot2::theme(
      panel.grid.major.x = ggplot2::element_blank(), legend.position = "top",
      legend.justification = "left",
      legend.title = ggplot2::element_blank(),
      legend.key.size = grid::unit(3.6, "mm"),
      legend.text = ggplot2::element_text(size = 8.5),
      legend.margin = ggplot2::margin(0, 0, 4, 0),
      legend.box.margin = ggplot2::margin(l = -58)
    )
}

#' @noRd
plot_four_group_path <- function(volume_by_year, verbose = TRUE) {
  group_path <- volume_by_year |>
    dplyr::filter(.data$specialty %in% four_group_specialties) |>
    dplyr::mutate(surgeon_group = factor(name_four_groups(.data$specialty),
                                         four_group_names)) |>
    dplyr::arrange(.data$surgeon_group, .data$year)
  log_table(dplyr::filter(group_path, .data$year %in% c(2013, 2023, 2024)),
            "Path of each group", verbose)
  panel_text <- group_path |>
    dplyr::filter(.data$year %in% c(2013, 2023)) |>
    dplyr::mutate(each = .data$n_services / .data$n_surgeons) |>
    dplyr::summarise(
      panel_label = sprintf(
        "%d to %d surgeons\n%.1f to %.1f slings each",
        as.integer(.data$n_surgeons[1]), as.integer(.data$n_surgeons[2]),
        .data$each[1], .data$each[2]
      ), .by = "surgeon_group"
    )
  other_groups <- dplyr::rename(group_path, other_group = "surgeon_group") |>
    dplyr::filter(.data$year <= 2023)
  each_lines <- tidyr::expand_grid(each = c(15, 20, 25),
                                   n_surgeons = c(34, 640)) |>
    dplyr::mutate(n_services = .data$each * .data$n_surgeons)
  year_labels <- dplyr::filter(group_path, .data$year %in% c(2013, 2023)) |>
    dplyr::mutate(
      nudge = ifelse(.data$surgeon_group == four_group_names[1],
                     ifelse(.data$year == 2013, 0.80, 1.17),
                     ifelse(.data$year == 2013, 1.24, 0.80))
    )
  ggplot2::ggplot(group_path,
                  ggplot2::aes(.data$n_surgeons, .data$n_services)) +
    ggplot2::geom_line(data = each_lines,
                       ggplot2::aes(group = .data$each), color = "#c4c4c4",
                       linewidth = 0.35, linetype = "22") +
    ggplot2::geom_path(data = other_groups,
                       ggplot2::aes(group = .data$other_group),
                       color = "#dedede", linewidth = 0.7) +
    ggplot2::geom_path(data = dplyr::filter(group_path, .data$year <= 2023),
                       ggplot2::aes(color = .data$surgeon_group),
                       linewidth = 0.9, lineend = "round") +
    ggplot2::geom_point(data = dplyr::filter(group_path, .data$year <= 2023),
                        ggplot2::aes(fill = .data$surgeon_group), shape = 21,
                        size = 2.1, color = "white", stroke = 0.5) +
    ggplot2::geom_point(data = dplyr::filter(group_path, .data$year == 2024),
                        ggplot2::aes(color = .data$surgeon_group), shape = 21,
                        size = 2, fill = "white", stroke = 0.8) +
    ggplot2::geom_text(data = year_labels,
                       ggplot2::aes(.data$n_surgeons * .data$nudge,
                                    label = .data$year),
                       size = 2.7, family = "Inter", color = ink[["primary"]]) +
    ggplot2::geom_text(data = panel_text,
                       ggplot2::aes(600, 720, label = .data$panel_label),
                       hjust = 1, vjust = 0, size = 2.7, lineheight = 1.1,
                       family = "Inter", color = ink[["secondary"]]) +
    ggplot2::facet_wrap(
      ggplot2::vars(.data$surgeon_group), nrow = 2,
      labeller = ggplot2::as_labeller(function(group_names) {
        stringr::str_replace(group_names, "Urogynecologists, ",
                             "Urogynecologists,\n")
      })
    ) +
    ggplot2::scale_color_manual(values = four_group_colors) +
    ggplot2::scale_fill_manual(values = four_group_colors) +
    ggplot2::scale_x_log10(breaks = c(50, 100, 200, 400),
                           name = "Observed surgeons in the year (ratio scale)") +
    ggplot2::scale_y_log10(breaks = c(1000, 3000, 9000), labels = scales::comma,
                           name = "Observed sling services in the year") +
    ggplot2::coord_cartesian(xlim = c(34, 640), ylim = c(640, 11500),
                             expand = FALSE) +
    ggplot2::labs(
      title = "The number of surgeons changed\nmore than slings per surgeon",
      subtitle = paste0(
        "One point a year from 2013; gray lines are the other groups.\n",
        "Dashed lines mark 15, 20 and 25 slings per surgeon."
      ),
      caption = paste0(
        "Open points: 2024, added after the main analysis. Surgeons with fewer\n",
        "than 11 Medicare sling patients in a year are hidden, so not counted."
      )
    ) +
    showcase_theme() +
    ggplot2::theme(
      strip.text = ggplot2::element_text(size = 9.5, face = "bold", hjust = 0,
                                         color = ink[["primary"]]),
      axis.text = ggplot2::element_text(size = 8.5),
      panel.spacing = grid::unit(4, "mm"),
      panel.grid.major = ggplot2::element_blank(),
      panel.border = ggplot2::element_rect(fill = NA, color = ink[["grid"]])
    )
}

#' @noRd
build_board_procedures <- function(procedure_counts, verbose = TRUE) {
  # a missing count is one that Medicare's rule hides, so it is dropped
  shown_counts <- dplyr::filter(procedure_counts, !is.na(.data$n_2013),
                                !is.na(.data$n_2023))
  check_table(shown_counts,
              c("surgeon_group", "procedure", "n_2013", "active_2013",
                "n_2023", "active_2023"),
              c("surgeon_group", "procedure"), "Procedures by board")
  stop_if_small(c(shown_counts$n_2013, shown_counts$n_2023),
                "The procedure table")
  board_procedures <- shown_counts |>
    dplyr::mutate(
      pct_2013 = 100 * .data$n_2013 / .data$active_2013,
      pct_2023 = 100 * .data$n_2023 / .data$active_2023,
      pct_change = 100 * (.data$pct_2023 / .data$pct_2013 - 1),
      surgeon_group = factor(.data$surgeon_group, four_group_names[3:4])
    ) |>
    dplyr::arrange(.data$surgeon_group, .data$pct_change)
  log_table(board_procedures, "Procedures by board", verbose)
  board_procedures
}

#' @noRd
plot_board_procedures <- function(procedure_counts, verbose = TRUE) {
  board_procedures <- build_board_procedures(procedure_counts, verbose) |>
    dplyr::mutate(
      ratio = .data$pct_2023 / .data$pct_2013,
      is_sling = .data$procedure == "Sling",
      row_key = forcats::fct_reorder(
        paste(.data$surgeon_group, .data$procedure, sep = "|"), -.data$ratio
      ),
      row_text = ifelse(
        pmax(.data$pct_2013, .data$pct_2023) < 1,
        sprintf("%.2f%% to %.2f%%", .data$pct_2013, .data$pct_2023),
        sprintf("%.1f%% to %.1f%%", .data$pct_2013, .data$pct_2023)
      ),
      row_color = ifelse(.data$is_sling, as.character(.data$surgeon_group),
                         "Other")
    )
  ggplot2::ggplot(board_procedures,
                  ggplot2::aes(.data$ratio, .data$row_key)) +
    ggplot2::geom_vline(xintercept = 1, color = ink[["primary"]],
                        linewidth = 0.5) +
    ggplot2::geom_segment(
      ggplot2::aes(x = 1, xend = .data$ratio, yend = .data$row_key,
                   color = .data$row_color,
                   linewidth = .data$is_sling), lineend = "round"
    ) +
    ggplot2::geom_point(ggplot2::aes(color = .data$row_color,
                                     size = .data$is_sling)) +
    ggplot2::geom_text(ggplot2::aes(x = 45, label = .data$row_text),
                       hjust = 1, size = 2.9, family = "Inter",
                       color = ink[["secondary"]]) +
    ggplot2::facet_wrap(ggplot2::vars(.data$surgeon_group), ncol = 1,
                        scales = "free_y") +
    ggplot2::scale_color_manual(values = c(four_group_colors,
                                           Other = "#a8a8a8")) +
    ggplot2::scale_linewidth_manual(values = c(`TRUE` = 2, `FALSE` = 0.9)) +
    ggplot2::scale_size_manual(values = c(`TRUE` = 4.4, `FALSE` = 2.6)) +
    ggplot2::scale_x_log10(
      limits = c(0.2, 45), breaks = c(0.25, 0.5, 1, 2, 4),
      labels = c("a quarter", "half", "same", "2x", "4x"),
      name = NULL
    ) +
    ggplot2::scale_y_discrete(
      labels = function(keys) stringr::str_remove(keys, "^.*\\|"), name = NULL
    ) +
    ggplot2::labs(
      title = "Slings fell further among general\nurologists than general OB/GYNs",
      subtitle = paste0(
        "Percent of active physicians observed doing each procedure in\n",
        "2023, compared with 2013. The two percents are on the right."
      ),
      caption = paste0(
        "Exploratory. A physician counts only with at least 11 Medicare patients for\n",
        "the procedure in the year. Left out because Medicare hides the count: bulking\n",
        "and botulinum toxin for OB/GYNs, hysterectomy for urologists."
      )
    ) +
    showcase_theme() +
    ggplot2::theme(
      strip.text = ggplot2::element_text(size = 10.5, face = "bold", hjust = 0,
                                         color = ink[["primary"]]),
      axis.text.y = ggplot2::element_text(color = ink[["primary"]], size = 9.5),
      axis.text.x = ggplot2::element_text(size = 8),
      panel.grid.major.y = ggplot2::element_blank(),
      panel.spacing = grid::unit(5, "mm")
    )
}

#' @noRd
plot_board_gaps <- function(board_checks, verbose = TRUE) {
  check_table(board_checks,
              c("check_order", "check_label", "surgeon_group", "risk_ratio",
                "conf_low", "conf_high"),
              c("check_order", "surgeon_group"), "Checks by board")
  assertthat::assert_that(
    !any(stringr::str_detect(tolower(board_checks$check_label), "billing")),
    msg = paste("Stop. Billing status by board would give away a count",
                "under 11, so it can't be shown.")
  )
  assertthat::assert_that(
    all(board_checks$conf_low < board_checks$risk_ratio,
        board_checks$risk_ratio < board_checks$conf_high),
    msg = "Stop. A risk ratio lies outside its interval."
  )
  log_table(board_checks, "Gap checks by board", verbose)
  gap_rows <- dplyr::mutate(
    board_checks,
    surgeon_group = factor(.data$surgeon_group, four_group_names[1:2]),
    row_height = -1.55 * .data$check_order -
      ifelse(.data$surgeon_group == four_group_names[2], 0.52, 0)
  )
  row_labels <- dplyr::distinct(gap_rows, .data$check_order,
                                .data$check_label)
  ggplot2::ggplot(gap_rows, ggplot2::aes(.data$risk_ratio, .data$row_height)) +
    ggplot2::geom_vline(xintercept = 1, color = ink[["primary"]],
                        linewidth = 0.6) +
    ggplot2::geom_segment(
      ggplot2::aes(x = .data$conf_low, xend = .data$conf_high,
                   yend = .data$row_height, color = .data$surgeon_group),
      linewidth = 3.4, lineend = "round", alpha = 0.35, show.legend = FALSE
    ) +
    ggplot2::geom_point(ggplot2::aes(color = .data$surgeon_group), size = 6.6) +
    ggplot2::geom_text(ggplot2::aes(label = sprintf("%.2f", .data$risk_ratio)),
                       color = "white", size = 2.1, fontface = "bold",
                       family = "Inter") +
    ggplot2::geom_text(
      data = row_labels,
      ggplot2::aes(1.03, -1.55 * .data$check_order + 0.47,
                   label = .data$check_label),
      hjust = 0, size = 3.1, family = "Inter", color = ink[["primary"]]
    ) +
    ggplot2::scale_color_manual(
      values = four_group_colors[1:2],
      labels = c("Urogynecologists, OB/GYN-trained, vs general OB/GYNs",
                 "Urogynecologists, urology-trained, vs general urologists")
    ) +
    ggplot2::scale_x_log10(limits = c(0.97, 4.1), breaks = c(1, 1.5, 2, 3),
                           labels = c("1, no difference", "1.5", "2",
                                      "3 times"),
                           name = NULL, expand = c(0, 0)) +
    ggplot2::scale_y_continuous(limits = c(-6.8, -0.75), breaks = NULL,
                                name = NULL, expand = c(0, 0)) +
    ggplot2::guides(color = ggplot2::guide_legend(
      nrow = 2, override.aes = list(size = 3.4)
    )) +
    ggplot2::labs(
      title = "The gap held within\nboth specialties",
      subtitle = paste0(
        "How many times as likely urogynecologists were to have slings\n",
        "observed again, against generalists trained in the same field."
      ),
      caption = paste0(
        "Exploratory. Bars are 95% confidence intervals. All rows but the first adjust\n",
        "for starting volume. We had no certification dates for the urology board.\n",
        "Medicare hides surgeons with fewer than 11 sling patients in a year."
      )
    ) +
    showcase_theme() +
    ggplot2::theme(
      panel.grid.major.y = ggplot2::element_blank(), legend.position = "top",
      legend.justification = "left",
      legend.title = ggplot2::element_blank(),
      legend.text = ggplot2::element_text(size = 8.8),
      legend.key.height = grid::unit(4, "mm"),
      legend.margin = ggplot2::margin(0, 0, 2, 0),
      axis.text.x = ggplot2::element_text(hjust = 0.1)
    )
}

#' Draw every sling figure for four surgeon groups
#'
#' Redraws the paper's figures and the five extra ones with general urologists,
#' general OB/GYNs, and urogynecologists of each board shown separately. It
#' reads saved group totals only. Existing figures are left as they are.
#'
#' @param input_folder Folder with the saved yearly totals and follow-up files.
#' @param table_folder Folder with `table_s1_ascertainment_by_year.csv`.
#' @param figure_folder Folder for the new figures. It is made if missing.
#' @param n_visible_certified Urogynecologists of both boards whose slings were
#'   observed again, as already reported. The two boards must add up to it.
#' @param verbose `TRUE` logs inputs, checks and file paths to the console.
#'
#' @return The file paths, invisibly.
#'
#' @importFrom assertthat assert_that is.string is.count
#' @importFrom dplyr mutate filter summarise inner_join
#' @importFrom forcats fct_reorder
#' @importFrom ggplot2 ggplot aes geom_point geom_ribbon ggsave
#' @importFrom patchwork wrap_plots
#' @importFrom purrr imap
#' @importFrom ragg agg_png
#' @importFrom readr read_csv
#' @importFrom stringr str_replace str_remove
#' @importFrom tidyr pivot_longer uncount expand_grid
#'
#' @examples
#' \dontrun{
#' # Example 1: the usual run, from the study folder
#' make_four_group_figures(
#'   input_folder = "inputs", table_folder = "tables",
#'   figure_folder = "figures/four_groups", n_visible_certified = 253,
#'   verbose = TRUE
#' )
#' #> [08:40:01] Dots: 842 surgeons in 4 groups
#' #> [08:40:03] Wrote .../four_groups/extra_1_surgeon_dots.png
#'
#' # Example 2: quietly, and count the files
#' figure_paths <- make_four_group_figures(
#'   input_folder = "inputs", table_folder = "tables",
#'   figure_folder = tempdir(), n_visible_certified = 253, verbose = FALSE
#' )
#' length(figure_paths)
#' #> [1] 18
#'
#' # Example 3: a total that the two boards don't add up to stops the run
#' try(make_four_group_figures(
#'   input_folder = "inputs", table_folder = "tables",
#'   figure_folder = tempdir(), n_visible_certified = 250, verbose = FALSE
#' ))
#' #> Error : Stop. The two boards do not add up to the known total.
#' }
#' @export
make_four_group_figures <- function(input_folder = "inputs",
                                    table_folder = "tables",
                                    figure_folder = "figures/four_groups",
                                    n_visible_certified = 253,
                                    verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(assertthat::is.string(input_folder),
                          assertthat::is.string(table_folder),
                          assertthat::is.string(figure_folder),
                          assertthat::is.count(n_visible_certified))
  read_saved <- function(folder, file_name) {
    file_path <- file.path(folder, file_name)
    assertthat::assert_that(file.exists(file_path),
                            msg = paste("Missing file:", file_path))
    log_step("Reading ", file_path, verbose = verbose)
    readr::read_csv(file_path, show_col_types = FALSE)
  }
  volume_with_2024 <- read_annual_specialty_volume(
    file.path(input_folder, "annual_specialty_volume_with_2024.csv"), verbose
  )
  main_volume <- dplyr::filter(volume_with_2024, .data$year <= 2023)
  concentration <- read_annual_concentration(
    file.path(input_folder, "annual_concentration_dec27.csv"), verbose
  )
  national_by_year <- read_saved(table_folder,
                                 "table_s1_ascertainment_by_year.csv")
  followup_counts <- recover_followup_counts(
    read_saved(input_folder, "followup_groups_dec27.csv"),
    read_saved(input_folder, "followup_ratios_dec27.csv"),
    read_saved(input_folder, "generalists_by_board_dec27.csv"),
    n_visible_certified, verbose
  )
  dir.create(figure_folder, recursive = TRUE, showWarnings = FALSE)
  figure_list <- list(
    paper_figure_1_flow = list(plot_cohort_flow(
      read_saved(input_folder, "cohort_table_dec27.csv"),
      read_saved(input_folder, "biller_totals_dec27.csv"), verbose, TRUE
    ), 7.4, 5.2),
    paper_figure_2_volume = list(plot_clinical_volume(main_volume, verbose),
                                 6.5, 4.2),
    paper_figure_3_shift = list(plot_four_group_shift(main_volume, verbose),
                                7.6, 4),
    appendix_7_concentration = list(plot_group_concentration(
      main_volume, concentration,
      read_saved(input_folder, "annual_gini_by_group_dec27.csv"), verbose
    ), 8.6, 3.8),
    extra_1_surgeon_dots = list(plot_four_group_dots(followup_counts, verbose),
                                5.2, 6),
    extra_2_shown_and_left_out = list(
      plot_four_group_iceberg(volume_with_2024, national_by_year, verbose),
      5.2, 6
    ),
    extra_3_surgeon_path = list(plot_four_group_path(volume_with_2024, verbose),
                                5.2, 6),
    extra_4_procedures = list(plot_board_procedures(
      read_saved(input_folder, "procedures_by_board_dec27.csv"), verbose
    ), 5.2, 6),
    extra_5_gap_checks = list(plot_board_gaps(
      read_saved(input_folder, "gap_checks_by_board_dec27.csv"), verbose
    ), 5.2, 6)
  )
  figure_paths <- purrr::imap(figure_list, function(figure_plan, file_stem) {
    save_showcase(figure_plan[[1]], file_stem, figure_folder, figure_plan[[2]],
                  figure_plan[[3]], verbose)
  }) |>
    unlist(use.names = FALSE)
  invisible(figure_paths)
}
