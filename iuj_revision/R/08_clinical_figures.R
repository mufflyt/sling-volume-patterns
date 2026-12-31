# The two main-text figures of the clinical version.

#' @noRd
clinical_colors <- c(
  "Urogynecologists, OB/GYN-trained" = "#257de0",
  "Urogynecologists, urology-trained" = "#f47230",
  "General urologists" = "#00b894", "General OB/GYNs*" = "#f2a600"
)

#' @noRd
label_clinical_groups <- function(annual_volume) {
  label_groups(annual_volume) |>
    dplyr::mutate(group_label = factor(
      names(clinical_colors)[as.integer(.data$group_label)],
      levels = names(clinical_colors)
    ))
}

#' @noRd
plot_clinical_volume <- function(annual_volume, verbose = TRUE) {
  clinical_groups <- label_clinical_groups(annual_volume)
  yearly_totals <- clinical_groups |>
    dplyr::summarise(n_services = sum(.data$n_services), .by = "year")
  log_table(yearly_totals, "Clinical volume figure", verbose)
  ggplot2::ggplot(clinical_groups,
                  ggplot2::aes(.data$year, .data$n_services)) +
    ggplot2::geom_col(
      ggplot2::aes(fill = .data$group_label), width = 0.72,
      position = ggplot2::position_stack(reverse = TRUE),
      color = "white", linewidth = 0.5
    ) +
    ggplot2::geom_text(
      data = yearly_totals,
      ggplot2::aes(label = scales::comma(.data$n_services)),
      vjust = -0.5, size = 2.7, color = ink[["primary"]]
    ) +
    ggplot2::scale_fill_manual(values = clinical_colors) +
    ggplot2::scale_x_continuous(breaks = 2013:2023, name = NULL) +
    ggplot2::scale_y_continuous(
      labels = scales::comma, name = "Observed sling services",
      expand = ggplot2::expansion(mult = c(0, 0.08))
    ) +
    ggplot2::guides(fill = ggplot2::guide_legend(nrow = 2, byrow = TRUE)) +
    figure_theme()
}

#' @noRd
plot_clinical_shift <- function(annual_volume, verbose = TRUE) {
  certification_names <- c("Urogynecologists", "General urologists and OB/GYNs")
  certified_series <- annual_volume |>
    dplyr::mutate(certification = ifelse(
      .data$specialty %in% urps_specialties,
      certification_names[1], certification_names[2]
    )) |>
    dplyr::summarise(n_services = sum(.data$n_services),
                     n_surgeons = sum(.data$n_surgeons),
                     .by = c("year", "certification")) |>
    dplyr::mutate(share_pct = 100 * .data$n_services / sum(.data$n_services),
                  .by = "year")
  log_table(certified_series, "Clinical shift figure", verbose)
  one_panel <- function(value_column, axis_name, upper_limit, title,
                        label_format) {
    endpoint_rows <- dplyr::filter(certified_series,
                                   .data$year %in% c(2013, 2023))
    ggplot2::ggplot(certified_series,
                    ggplot2::aes(.data$year, .data[[value_column]],
                                 color = .data$certification)) +
      ggplot2::geom_line(linewidth = 0.8) +
      ggplot2::geom_point(size = 2) +
      ggplot2::geom_text(
        data = endpoint_rows,
        ggplot2::aes(
          x = .data$year + ifelse(.data$year == 2013, -0.35, 0.25),
          y = .data[[value_column]] + upper_limit * ifelse(
            .data$certification == certification_names[1], 0.06, -0.08
          ),
          label = sprintf(label_format, .data[[value_column]])
        ),
        size = 3, color = ink[["primary"]], show.legend = FALSE
      ) +
      ggplot2::scale_color_manual(
        values = stats::setNames(c("#257de0", "#00b894"), certification_names),
        breaks = certification_names
      ) +
      ggplot2::scale_x_continuous(
        breaks = seq(2013, 2023, 2), name = NULL,
        expand = ggplot2::expansion(add = 1)
      ) +
      ggplot2::scale_y_continuous(limits = c(0, upper_limit),
                                  expand = c(0, 0), name = axis_name) +
      ggplot2::labs(title = title) +
      figure_theme() +
      ggplot2::theme(plot.title = ggplot2::element_text(
        size = 10, face = "bold"
      ))
  }
  patchwork::wrap_plots(
    one_panel("share_pct", "Percent of observed services", 100,
              "A. Who performed the slings", "%.1f%%"),
    one_panel("n_surgeons", "Observable surgeons", 460,
              "B. How many surgeons were observable", "%.0f"),
    nrow = 1, guides = "collect"
  ) &
    ggplot2::theme(legend.position = "top")
}
