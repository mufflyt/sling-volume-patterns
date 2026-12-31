# Five extra figures for the sling paper, a talk or a poster.
# They read saved group totals only. No physician-level data is used.

#' @noRd
showcase_colors <- c("Urogynecologists" = "#257de0", "Generalists" = "#00b894")

#' @noRd
showcase_theme <- function() {
  ggplot2::theme_minimal(base_size = 11, base_family = "Inter") +
    ggplot2::theme(
      text = ggplot2::element_text(color = ink[["primary"]]),
      axis.text = ggplot2::element_text(color = ink[["secondary"]], size = 9.5),
      axis.title = ggplot2::element_text(color = ink[["secondary"]], size = 9.5),
      axis.title.y = ggplot2::element_text(
        margin = ggplot2::margin(r = 8), angle = 90
      ),
      panel.grid.minor = ggplot2::element_blank(),
      panel.grid.major = ggplot2::element_line(color = ink[["grid"]],
                                               linewidth = 0.3),
      plot.title = ggplot2::element_text(size = 16, face = "bold",
                                         lineheight = 1.05),
      plot.subtitle = ggplot2::element_text(
        size = 10.5, color = ink[["secondary"]], lineheight = 1.15,
        margin = ggplot2::margin(t = 4, b = 10)
      ),
      plot.caption = ggplot2::element_text(
        size = 8.5, color = ink[["secondary"]], hjust = 0, lineheight = 1.15,
        margin = ggplot2::margin(t = 10)
      ),
      plot.title.position = "plot", plot.caption.position = "plot",
      legend.position = "none",
      plot.margin = ggplot2::margin(14, 14, 12, 14),
      plot.background = ggplot2::element_rect(fill = "white", color = NA)
    )
}

#' @noRd
stop_if_small <- function(counts, label) {
  assertthat::assert_that(
    all(counts >= 11),
    msg = paste0("Stop. ", label, " holds a count under 11.")
  )
}

#' @noRd
build_surgeon_dots <- function(status_counts, n_columns = 18, verbose = TRUE) {
  check_table(status_counts,
              c("physician_group", "n_group", "n_slings_visible_again",
                "n_billing_without_visible_slings", "n_no_longer_billing"),
              "physician_group", "Status counts")
  status_long <- status_counts |>
    tidyr::pivot_longer(
      c("n_slings_visible_again", "n_billing_without_visible_slings",
        "n_no_longer_billing"), names_to = "status", values_to = "n_surgeons"
    ) |>
    dplyr::mutate(status = dplyr::recode(
      .data$status, n_slings_visible_again = "Slings observed again",
      n_billing_without_visible_slings = "Billing, slings not observed",
      n_no_longer_billing = "No longer billing"
    ))
  group_sums <- status_long |>
    dplyr::summarise(n_summed = sum(.data$n_surgeons),
                     n_group = dplyr::first(.data$n_group),
                     .by = "physician_group")
  assertthat::assert_that(all(group_sums$n_summed == group_sums$n_group),
                          msg = "Stop. The status counts do not add up.")
  stop_if_small(status_long$n_surgeons, "The status table")
  surgeon_dots <- status_long |>
    tidyr::uncount(.data$n_surgeons) |>
    dplyr::mutate(
      dot_number = dplyr::row_number() - 1,
      dot_column = .data$dot_number %% n_columns,
      dot_row = .data$dot_number %/% n_columns, .by = "physician_group"
    )
  log_step("Dots: ", nrow(surgeon_dots), " surgeons", verbose = verbose)
  surgeon_dots
}

#' @noRd
plot_surgeon_dots <- function(status_counts, verbose = TRUE) {
  surgeon_dots <- build_surgeon_dots(status_counts, verbose = verbose) |>
    dplyr::mutate(
      physician_group = factor(.data$physician_group, names(showcase_colors)),
      dot_look = paste(.data$physician_group, .data$status)
    )
  headline_numbers <- status_counts |>
    dplyr::mutate(
      physician_group = factor(.data$physician_group, names(showcase_colors)),
      big_number = sprintf("%.1f%%",
                           100 * .data$n_slings_visible_again / .data$n_group),
      small_text = sprintf("%d of %d %s", .data$n_slings_visible_again,
                           .data$n_group, tolower(.data$physician_group))
    )
  dot_fill <- c(
    "Urogynecologists Slings observed again" = "#257de0",
    "Urogynecologists Billing, slings not observed" = "#b6d5f8",
    "Urogynecologists No longer billing" = "white",
    "Generalists Slings observed again" = "#00b894",
    "Generalists Billing, slings not observed" = "#b5e8dc",
    "Generalists No longer billing" = "white"
  )
  dot_edge <- dplyr::if_else(dot_fill == "white", "#a8a8a8", dot_fill)
  names(dot_edge) <- names(dot_fill)
  ggplot2::ggplot(surgeon_dots, ggplot2::aes(.data$dot_column, .data$dot_row)) +
    ggplot2::geom_point(
      ggplot2::aes(fill = .data$dot_look, color = .data$dot_look),
      shape = 21, size = 2.15, stroke = 0.45
    ) +
    ggplot2::geom_text(
      data = headline_numbers,
      ggplot2::aes(-0.5, -4.6, label = .data$big_number),
      hjust = 0, size = 11, fontface = "bold", family = "Inter",
      color = ink[["primary"]]
    ) +
    ggplot2::geom_text(
      data = headline_numbers,
      ggplot2::aes(-0.5, -1.9, label = .data$small_text),
      hjust = 0, size = 3.3, family = "Inter", color = ink[["secondary"]]
    ) +
    ggplot2::facet_wrap(ggplot2::vars(.data$physician_group), nrow = 1) +
    ggplot2::scale_fill_manual(values = dot_fill) +
    ggplot2::scale_color_manual(values = dot_edge) +
    ggplot2::scale_y_reverse(limits = c(25, -7),
                             expand = ggplot2::expansion(0)) +
    ggplot2::coord_fixed(clip = "off") +
    ggplot2::labs(
      x = NULL, y = NULL,
      title = "Who still had slings in Medicare\nnine years later?",
      subtitle = paste0(
        "Each dot is one of the 842 surgeons observed in 2013 or 2014.\n",
        "Dark: slings observed again in 2022 or 2023. Pale: still billing\n",
        "Medicare, slings not observed. Ring: no longer billing."
      ),
      caption = paste0(
        "Exploratory. Not observed is not the same as stopped: Medicare hides\n",
        "surgeons who treat fewer than 11 sling patients in a year."
      )
    ) +
    showcase_theme() +
    ggplot2::theme(
      axis.text = ggplot2::element_blank(), axis.title = ggplot2::element_blank(),
      panel.grid.major = ggplot2::element_blank(),
      strip.text = ggplot2::element_blank(),
      panel.spacing = grid::unit(8, "mm")
    )
}

#' @noRd
build_iceberg <- function(volume_by_year, national_by_year, verbose = TRUE) {
  check_table(volume_by_year, c("year", "specialty", "n_services"),
              c("year", "specialty"), "Volume by year")
  check_table(national_by_year, c("year", "national_services"), "year",
              "National totals")
  observed_parts <- volume_by_year |>
    dplyr::mutate(part = dplyr::if_else(
      .data$specialty %in% urps_specialties, "Urogynecologists", "Generalists"
    )) |>
    dplyr::summarise(n_services = sum(.data$n_services),
                     .by = c("year", "part"))
  hidden_part <- observed_parts |>
    dplyr::summarise(n_observed = sum(.data$n_services), .by = "year") |>
    dplyr::inner_join(national_by_year, by = "year",
                      relationship = "one-to-one") |>
    dplyr::transmute(.data$year, part = "Not observed",
                     n_services = .data$national_services - .data$n_observed)
  assertthat::assert_that(all(hidden_part$n_services > 0),
                          msg = "Stop. More observed than national services.")
  iceberg_parts <- dplyr::bind_rows(observed_parts, hidden_part)
  log_table(dplyr::filter(iceberg_parts, .data$year %in% c(2013, 2023, 2024)),
            "Iceberg, first and last years", verbose)
  iceberg_parts
}

#' @noRd
plot_iceberg <- function(volume_by_year, national_by_year, verbose = TRUE) {
  iceberg_parts <- build_iceberg(volume_by_year, national_by_year, verbose) |>
    tidyr::pivot_wider(names_from = "part", values_from = "n_services")
  main_years <- dplyr::filter(iceberg_parts, .data$year <= 2023)
  later_years <- dplyr::filter(iceberg_parts, .data$year >= 2023)
  draw_part <- function(part_rows, low, high, fill, alpha = 1) {
    ggplot2::geom_ribbon(
      data = part_rows,
      ggplot2::aes(ymin = {{ low }}, ymax = {{ high }}), fill = fill,
      alpha = alpha, color = "white", linewidth = 0.5
    )
  }
  label_rows <- tibble::tribble(
    ~year, ~height, ~label_text, ~label_color,
    2018, 5000, "Urogynecologists", "white",
    2018, 12250, "Generalists", ink[["primary"]],
    2018, -8200, "Not observed", "white"
  )
  ggplot2::ggplot(main_years, ggplot2::aes(.data$year)) +
    draw_part(main_years, -.data$`Not observed`, 0, "#0e3d7e") +
    draw_part(main_years, 0, .data$Urogynecologists,
              showcase_colors[["Urogynecologists"]]) +
    draw_part(main_years, .data$Urogynecologists,
              .data$Urogynecologists + .data$Generalists,
              showcase_colors[["Generalists"]]) +
    draw_part(later_years, -.data$`Not observed`, 0, "#0e3d7e", 0.45) +
    draw_part(later_years, 0, .data$Urogynecologists,
              showcase_colors[["Urogynecologists"]], 0.45) +
    draw_part(later_years, .data$Urogynecologists,
              .data$Urogynecologists + .data$Generalists,
              showcase_colors[["Generalists"]], 0.45) +
    ggplot2::geom_hline(yintercept = 0, color = "white", linewidth = 1.4) +
    ggplot2::geom_text(
      data = label_rows,
      ggplot2::aes(y = .data$height, label = .data$label_text),
      color = label_rows$label_color, fontface = "bold", family = "Inter",
      size = 4
    ) +
    ggplot2::annotate("text", x = 2018, y = -10200, color = "white", size = 3.1,
                      family = "Inter", lineheight = 1.05, vjust = 1,
                      label = paste0("mostly surgeons with fewer than\n",
                                     "11 patients, whom Medicare hides")) +
    ggplot2::scale_x_continuous(
      breaks = c(2013, 2015, 2017, 2019, 2021, 2024), name = NULL, expand = ggplot2::expansion(mult = 0.01)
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
        "and other clinicians. Faded: 2024, added after the main analysis."
      )
    ) +
    showcase_theme() +
    ggplot2::theme(panel.grid.major.x = ggplot2::element_blank())
}

#' @noRd
build_surgeon_path <- function(volume_by_year, verbose = TRUE) {
  check_table(volume_by_year,
              c("year", "specialty", "n_services", "n_surgeons"),
              c("year", "specialty"), "Volume by year")
  surgeon_path <- volume_by_year |>
    dplyr::mutate(surgeon_group = dplyr::if_else(
      .data$specialty %in% urps_specialties, "Urogynecologists", "Generalists"
    )) |>
    dplyr::summarise(n_services = sum(.data$n_services),
                     n_surgeons = sum(.data$n_surgeons),
                     .by = c("year", "surgeon_group")) |>
    dplyr::arrange(.data$surgeon_group, .data$year)
  log_table(surgeon_path, "Surgeon path", verbose)
  surgeon_path
}

#' @noRd
plot_surgeon_path <- function(volume_by_year, verbose = TRUE) {
  surgeon_path <- build_surgeon_path(volume_by_year, verbose)
  main_path <- dplyr::filter(surgeon_path, .data$year <= 2023)
  later_path <- dplyr::filter(surgeon_path, .data$year >= 2023)
  end_labels <- tibble::tribble(
    ~surgeon_group, ~year, ~nudge_x, ~nudge_y, ~label_text,
    "Generalists", 2013, 24, -120, "2013",
    "Generalists", 2020, 22, -260, "2020",
    "Generalists", 2023, -27, 120, "2023",
    "Generalists", 2024, 28, -90, "2024",
    "Urogynecologists", 2019, -24, 120, "2019",
    "Urogynecologists", 2020, 22, -260, "2020",
    "Urogynecologists", 2023, 50, -190, "2013, 2023",
    "Urogynecologists", 2024, -28, 60, "2024"
  ) |>
    dplyr::left_join(surgeon_path, by = c("surgeon_group", "year"),
                     relationship = "one-to-one")
  volume_lines <- tidyr::expand_grid(per_surgeon = c(15, 20, 25),
                                     n_surgeons = c(0, 500)) |>
    dplyr::mutate(n_services = .data$per_surgeon * .data$n_surgeons) |>
    dplyr::mutate(
      n_surgeons = pmin(.data$n_surgeons, 11700 / .data$per_surgeon),
      n_services = .data$per_surgeon * .data$n_surgeons
    )
  line_labels <- tibble::tibble(
    per_surgeon = c(15, 20, 25), n_surgeons = c(490, 490, 452)
  ) |>
    dplyr::mutate(n_services = .data$per_surgeon * .data$n_surgeons)
  ggplot2::ggplot(surgeon_path,
                  ggplot2::aes(.data$n_surgeons, .data$n_services)) +
    ggplot2::geom_line(
      data = volume_lines, ggplot2::aes(group = .data$per_surgeon),
      color = "#c4c4c4", linewidth = 0.4, linetype = "22"
    ) +
    ggplot2::geom_label(
      data = line_labels,
      ggplot2::aes(label = paste(.data$per_surgeon, "each")), size = 2.9,
      color = ink[["secondary"]], fill = "white", label.size = 0,
      family = "Inter", label.padding = grid::unit(0.8, "mm")
    ) +
    ggplot2::geom_path(
      data = main_path, ggplot2::aes(color = .data$surgeon_group),
      linewidth = 1.1, lineend = "round", linejoin = "round"
    ) +
    ggplot2::geom_path(
      data = later_path, ggplot2::aes(color = .data$surgeon_group),
      linewidth = 0.7, linetype = "11"
    ) +
    ggplot2::geom_point(
      data = main_path, ggplot2::aes(fill = .data$surgeon_group),
      shape = 21, size = 2.9, color = "white", stroke = 0.7
    ) +
    ggplot2::geom_point(
      data = dplyr::filter(surgeon_path, .data$year == 2024),
      ggplot2::aes(color = .data$surgeon_group), shape = 21, size = 2.6,
      fill = "white", stroke = 0.9
    ) +
    ggplot2::geom_text(
      data = end_labels,
      ggplot2::aes(.data$n_surgeons + .data$nudge_x,
                   .data$n_services + .data$nudge_y, label = .data$label_text),
      size = 3.1, family = "Inter", color = ink[["primary"]]
    ) +
    ggplot2::annotate("text", x = c(268, 330), y = c(9300, 4300),
                      label = c("Urogynecologists", "Generalists"),
                      fontface = "bold", size = 4.1, family = "Inter",
                      color = ink[["primary"]]) +
    ggplot2::scale_color_manual(values = showcase_colors) +
    ggplot2::scale_fill_manual(values = showcase_colors) +
    ggplot2::scale_x_continuous(limits = c(0, 520), expand = c(0, 0),
                                name = "Observed surgeons in the year") +
    ggplot2::scale_y_continuous(limits = c(0, 11900), expand = c(0, 0),
                                labels = scales::comma,
                                name = "Observed sling services in the year") +
    ggplot2::labs(
      title = "Fewer generalists,\nnot fewer slings each",
      subtitle = paste0(
        "One point a year from 2013. Generalists moved down and\n",
        "left, but each still did about 17 to 20 a year (dashed lines)."
      ),
      caption = paste0(
        "Open points: 2024, added after the main analysis. Surgeons with fewer\n",
        "than 11 Medicare sling patients in a year are hidden, so not counted."
      )
    ) +
    showcase_theme()
}

#' @noRd
build_procedure_change <- function(urologist_procedures, verbose = TRUE) {
  check_table(urologist_procedures,
              c("procedure", "n_2013", "active_2013", "n_2023", "active_2023"),
              "procedure", "Procedure counts")
  stop_if_small(c(urologist_procedures$n_2013, urologist_procedures$n_2023),
                "The procedure table")
  procedure_change <- urologist_procedures |>
    tidyr::pivot_longer(-"procedure", names_to = c("measure", "year"),
                        names_sep = "_", values_to = "n_physicians") |>
    tidyr::pivot_wider(names_from = "measure", values_from = "n_physicians") |>
    dplyr::mutate(year = as.integer(.data$year),
                  pct_active = 100 * .data$n / .data$active)
  log_table(procedure_change, "Procedures of general urologists", verbose)
  procedure_change
}

#' @noRd
plot_procedure_change <- function(urologist_procedures, verbose = TRUE) {
  procedure_change <- build_procedure_change(urologist_procedures, verbose) |>
    dplyr::mutate(is_sling = .data$procedure == "Sling")
  end_labels <- procedure_change |>
    dplyr::filter(.data$year == 2023) |>
    dplyr::mutate(
      label_height = dplyr::case_when(
        .data$procedure == "Urethral bulking" ~ .data$pct_active * 1.12,
        .data$procedure == "Prolapse repair" ~ .data$pct_active * 0.93,
        .data$procedure == "Sling" ~ .data$pct_active * 0.86,
        TRUE ~ .data$pct_active
      ),
      label_text = sprintf("%s  %.1f%%", .data$procedure, .data$pct_active)
    )
  start_labels <- procedure_change |>
    dplyr::filter(.data$year == 2013) |>
    dplyr::mutate(label_height = dplyr::case_when(
      .data$procedure == "Urethral bulking" ~ .data$pct_active * 0.92,
      .data$procedure == "Prolapse repair" ~ .data$pct_active * 1.05,
      .data$procedure == "Sling" ~ .data$pct_active * 1.06,
      TRUE ~ .data$pct_active
    ))
  sling_look <- c("TRUE" = showcase_colors[["Generalists"]],
                  "FALSE" = "#a8a8a8")
  ggplot2::ggplot(procedure_change,
                  ggplot2::aes(.data$year, .data$pct_active,
                               group = .data$procedure)) +
    ggplot2::geom_line(ggplot2::aes(color = as.character(.data$is_sling),
                                    linewidth = .data$is_sling),
                       lineend = "round") +
    ggplot2::geom_point(ggplot2::aes(fill = as.character(.data$is_sling),
                                     size = .data$is_sling),
                        shape = 21, color = "white", stroke = 0.9) +
    ggplot2::geom_text(
      data = end_labels,
      ggplot2::aes(2023.45, .data$label_height, label = .data$label_text,
                   fontface = ifelse(.data$is_sling, "bold", "plain")),
      hjust = 0, size = 3.3, family = "Inter", color = ink[["primary"]]
    ) +
    ggplot2::geom_text(
      data = start_labels,
      ggplot2::aes(2012.55, .data$label_height,
                   label = sprintf("%.1f%%", .data$pct_active),
                   fontface = ifelse(.data$is_sling, "bold", "plain")),
      hjust = 1, size = 3.3, family = "Inter", color = ink[["primary"]]
    ) +
    ggplot2::scale_color_manual(values = sling_look) +
    ggplot2::scale_fill_manual(values = sling_look) +
    ggplot2::scale_linewidth_manual(values = c("TRUE" = 2.4, "FALSE" = 0.8)) +
    ggplot2::scale_size_manual(values = c("TRUE" = 5.5, "FALSE" = 3)) +
    ggplot2::scale_x_continuous(limits = c(2011, 2034),
                                breaks = c(2013, 2023), name = NULL) +
    ggplot2::scale_y_log10(limits = c(0.42, 110), name = NULL) +
    ggplot2::labs(
      title = "Slings fell furthest among\ngeneral urologists",
      subtitle = paste0(
        "Percent of active general urologists observed doing each\n",
        "procedure, 2013 and 2023 (ratio scale)."
      ),
      caption = paste0(
        "Exploratory. A urologist counts only with at least 11 Medicare patients\n",
        "for the procedure in the year; Medicare hides smaller numbers."
      )
    ) +
    showcase_theme() +
    ggplot2::theme(axis.text.y = ggplot2::element_blank(),
                   panel.grid.major = ggplot2::element_blank(),
                   axis.text.x = ggplot2::element_text(size = 10.5))
}

#' @noRd
plot_gap_checks <- function(risk_ratios, verbose = TRUE) {
  check_table(risk_ratios,
              c("check_order", "check_label", "n_physicians", "risk_ratio",
                "ci_low", "ci_high"), "check_order", "Risk ratios")
  assertthat::assert_that(
    all(risk_ratios$ci_low < risk_ratios$risk_ratio,
        risk_ratios$risk_ratio < risk_ratios$ci_high),
    msg = "Stop. A risk ratio lies outside its interval."
  )
  log_table(risk_ratios, "Gap checks", verbose)
  gap_checks <- dplyr::mutate(risk_ratios, row_height = -.data$check_order)
  ggplot2::ggplot(gap_checks, ggplot2::aes(.data$risk_ratio, .data$row_height)) +
    ggplot2::geom_vline(xintercept = 1, color = ink[["primary"]],
                        linewidth = 0.6) +
    ggplot2::geom_segment(
      ggplot2::aes(x = .data$ci_low, xend = .data$ci_high,
                   yend = .data$row_height),
      color = "#9dc8f7", linewidth = 4.6, lineend = "round"
    ) +
    ggplot2::geom_point(size = 9, color = showcase_colors[["Urogynecologists"]]) +
    ggplot2::geom_text(ggplot2::aes(label = sprintf("%.2f", .data$risk_ratio)),
                       color = "white", size = 2.6, fontface = "bold",
                       family = "Inter") +
    ggplot2::geom_text(
      ggplot2::aes(1.04, .data$row_height + 0.45, label = .data$check_label),
      hjust = 0, size = 3.3, family = "Inter", color = ink[["primary"]]
    ) +
    ggplot2::annotate("text", x = 1.02, y = -7.85, label = "1 = no difference",
                      hjust = 0, size = 3, family = "Inter",
                      color = ink[["secondary"]]) +
    ggplot2::scale_x_log10(limits = c(0.97, 3.75), breaks = c(1, 1.5, 2, 3),
                           labels = c("1", "1.5", "2", "3 times"), name = NULL,
                           expand = c(0, 0)) +
    ggplot2::scale_y_continuous(limits = c(-8.1, -0.25), breaks = NULL,
                                name = NULL, expand = c(0, 0)) +
    ggplot2::labs(
      title = "The gap narrows, but it\nheld in every check",
      subtitle = paste0(
        "How many times as likely urogynecologists were as generalists to\n",
        "have slings observed again, under seven comparisons."
      ),
      caption = paste0(
        "Exploratory. Bars are 95% confidence intervals. All rows but the first\n",
        "adjust for starting volume. Medicare hides surgeons with fewer than 11\n",
        "sling patients in a year, so not observed does not mean stopped."
      )
    ) +
    showcase_theme() +
    ggplot2::theme(panel.grid.major.y = ggplot2::element_blank())
}

#' @noRd
save_showcase <- function(figure, file_stem, figure_folder, width_in, height_in,
                          verbose = TRUE) {
  figure_paths <- file.path(figure_folder, paste0(file_stem, c(".png", ".pdf")))
  ggplot2::ggsave(figure_paths[1], figure, device = ragg::agg_png,
                  width = width_in, height = height_in, dpi = 400, bg = "white")
  ggplot2::ggsave(figure_paths[2], figure, device = grDevices::cairo_pdf,
                  width = width_in, height = height_in, bg = "white")
  purrr::walk(figure_paths, function(figure_path) {
    log_step("Wrote ", normalizePath(figure_path), verbose = verbose)
  })
  figure_paths
}

#' Make five extra sling figures
#'
#' Reads the saved group totals, checks them, and writes five figures as PNG
#' and PDF. Inputs, checks and file paths are logged to the console only.
#'
#' @param input_folder Folder with `tracing_status_dec27.csv`,
#'   `annual_specialty_volume_with_2024.csv`, `risk_ratios_dec27.csv` and
#'   `urologist_procedures_dec27.csv`.
#' @param table_folder Folder with `table_s1_ascertainment_by_year.csv`.
#' @param figure_folder Folder for the figures. It is made if missing.
#' @param width_in,height_in Size of each figure in inches.
#' @param verbose `TRUE` logs each step to the console.
#'
#' @return The ten file paths, invisibly.
#'
#' @examples
#' \dontrun{
#' # The usual run, from the study folder. Writes ten files.
#' make_showcase_figures(
#'   input_folder = "inputs", table_folder = "tables",
#'   figure_folder = "figures/showcase", width_in = 5.2, height_in = 6,
#'   verbose = TRUE
#' )
#' # [15:50:01] Dots: 842 surgeons
#' # [15:50:03] Wrote .../figures/showcase/1_surgeon_dots.png
#'
#' # Larger figures for a poster, without the console log.
#' poster_paths <- make_showcase_figures(
#'   input_folder = "inputs", table_folder = "tables",
#'   figure_folder = "figures/poster", width_in = 7.8, height_in = 9,
#'   verbose = FALSE
#' )
#' length(poster_paths)
#' # [1] 10
#'
#' # A quick look in a temporary folder.
#' trial_paths <- make_showcase_figures(
#'   input_folder = "inputs", table_folder = "tables",
#'   figure_folder = tempdir(), width_in = 5.2, height_in = 6,
#'   verbose = FALSE
#' )
#' basename(trial_paths)[1:2]
#' # [1] "1_surgeon_dots.png" "1_surgeon_dots.pdf"
#' }
#'
#' @importFrom assertthat assert_that is.flag is.string
#' @importFrom dplyr mutate filter summarise inner_join transmute bind_rows
#' @importFrom ggplot2 ggplot aes geom_point geom_text geom_path geom_ribbon
#' @importFrom ggplot2 ggsave labs theme
#' @importFrom grDevices cairo_pdf
#' @importFrom purrr imap walk
#' @importFrom ragg agg_png
#' @importFrom readr read_csv
#' @importFrom tidyr pivot_longer pivot_wider uncount expand_grid
#' @importFrom tibble tibble tribble
#' @importFrom rlang .data
#' @export
make_showcase_figures <- function(input_folder = "inputs",
                                  table_folder = "tables",
                                  figure_folder = "figures/showcase",
                                  width_in = 5.2, height_in = 6,
                                  verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(assertthat::is.string(input_folder),
                          assertthat::is.string(table_folder),
                          assertthat::is.string(figure_folder),
                          assertthat::is.number(width_in), width_in > 0,
                          assertthat::is.number(height_in), height_in > 0)
  input_paths <- c(
    status = file.path(input_folder, "tracing_status_dec27.csv"),
    volume = file.path(input_folder, "annual_specialty_volume_with_2024.csv"),
    ratios = file.path(input_folder, "risk_ratios_dec27.csv"),
    procedures = file.path(input_folder, "urologist_procedures_dec27.csv"),
    national = file.path(table_folder, "table_s1_ascertainment_by_year.csv")
  )
  purrr::walk(input_paths, function(input_path) {
    assertthat::assert_that(file.exists(input_path),
                            msg = paste("Missing file:", input_path))
    log_step("Reading ", input_path, verbose = verbose)
  })
  read_counts <- function(input_path) {
    readr::read_csv(input_path, show_col_types = FALSE)
  }
  volume_by_year <- read_annual_specialty_volume(input_paths[["volume"]])
  dir.create(figure_folder, recursive = TRUE, showWarnings = FALSE)
  figure_list <- list(
    "1_surgeon_dots" = plot_surgeon_dots(read_counts(input_paths[["status"]]),
                                         verbose),
    "2_iceberg" = plot_iceberg(volume_by_year,
                               read_counts(input_paths[["national"]]), verbose),
    "3_surgeon_path" = plot_surgeon_path(volume_by_year, verbose),
    "4_procedures" = plot_procedure_change(
      read_counts(input_paths[["procedures"]]), verbose
    ),
    "5_gap_checks" = plot_gap_checks(read_counts(input_paths[["ratios"]]),
                                     verbose)
  )
  figure_paths <- purrr::imap(figure_list, function(figure, file_stem) {
    save_showcase(figure, file_stem, figure_folder, width_in, height_in, verbose)
  }) |>
    unlist(use.names = FALSE)
  invisible(figure_paths)
}
