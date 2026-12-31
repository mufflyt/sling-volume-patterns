#' @noRd
ink <- c(primary = "#191919", secondary = "#666666", grid = "#e6e6e6")

#' @noRd
group_colors <- c(
  "URPS, OB/GYN pathway" = "#257de0", "URPS, urology pathway" = "#f47230",
  "Non-URPS urology" = "#00b894", "Other non-URPS OB/GYN*" = "#f2a600"
)

#' @noRd
figure_theme <- function() {
  ggplot2::theme_minimal(base_size = 10, base_family = "sans") +
    ggplot2::theme(
      text = ggplot2::element_text(color = ink[["primary"]]),
      axis.text = ggplot2::element_text(color = ink[["secondary"]]),
      panel.grid.minor = ggplot2::element_blank(),
      panel.grid.major.x = ggplot2::element_blank(),
      panel.grid.major.y =
        ggplot2::element_line(color = ink[["grid"]], linewidth = 0.3),
      legend.position = "top", legend.justification = "left",
      legend.title = ggplot2::element_blank(),
      plot.background = ggplot2::element_rect(fill = "white", color = NA)
    )
}

#' @noRd
year_axis <- function() {
  ggplot2::scale_x_continuous(breaks = seq(2013, 2023, 2), name = NULL)
}

#' @noRd
build_flow_boxes <- function(cohort_table, biller_totals, verbose = TRUE,
                             plain_names = FALSE) {
  assertthat::assert_that(assertthat::is.flag(plain_names))
  # cohort_table and biller_totals are written by run_whole_study()
  check_table(cohort_table, c("specialty_group", "n_physicians",
                              "n_physician_years", "n_services"),
              "specialty_group", "Cohort table")
  check_table(biller_totals, c("biller_type", "n_billers", "n_services"),
              "biller_type", "Biller totals")
  biller_row <- function(wanted_type) {
    dplyr::filter(biller_totals, .data$biller_type == wanted_type)
  }
  cohort_row <- biller_row("OB/GYN or urology physician")
  organizations <- biller_row("Organization")
  other_clinicians <- biller_row("Other individual clinician")
  assertthat::assert_that(
    cohort_row$n_services == sum(cohort_table$n_services),
    msg = "Stop. The cohort and biller totals disagree."
  )
  box_order <- c("URPS (OB/GYN)", "URPS (urology)", "Urology",
                 "General OB/GYN", "MIGS")
  specialty_boxes <- tibble::tibble(
    specialty_group = box_order, x = c(1, 3, 5, 7, 9), y = 1.4, w = 1.85,
    h = 1.7,
    box_title = if (plain_names) {
      c("Urogynecologists,\nOB/GYN-trained", "Urogynecologists,\nurology-trained",
        "General\nurologists", "General\nOB/GYNs", "Minimally invasive\nsurgery")
    } else {
      c("URPS,\nOB/GYN pathway", "URPS,\nurology pathway",
        "Non-URPS\nurology", "Other non-URPS\nOB/GYN", "MIGS")
    },
    fill = c("#dbe9fb", "#fde4d8", "#d3f3ec", "#fdefcf", "#eeeeee")
  ) |>
    dplyr::left_join(cohort_table, by = "specialty_group",
                     relationship = "one-to-one") |>
    dplyr::mutate(box_text = sprintf(
      "%s\n%s physicians\n%s (%.1f%%)", .data$box_title,
      scales::comma(.data$n_physicians), scales::comma(.data$n_services),
      100 * .data$n_services / sum(.data$n_services)
    )) |>
    dplyr::select("x", "y", "w", "h", "box_text", "fill")
  flow_boxes <- tibble::tribble(
    ~x, ~y, ~w, ~h, ~box_text, ~fill,
    5, 9.2, 5.4, 1.1,
    paste0("All billers reporting code 57288, 2013 to 2023\n",
           scales::comma(sum(biller_totals$n_services)), " services"), "white",
    8.6, 7.4, 2.7, 1.5,
    paste0("Excluded: ", organizations$n_billers,
           " organizations\n(surgery centers, hospitals)\n",
           scales::comma(organizations$n_services), " services"), "#f4f4f4",
    8.6, 5.6, 2.7, 1.5,
    paste0("Excluded: ", other_clinicians$n_billers,
           " clinicians billing\nunder other specialties\n",
           scales::comma(other_clinicians$n_services), " services"), "#f4f4f4",
    5, 4.0, 5.4, 1.2,
    paste0("Analytic cohort: ", scales::comma(cohort_row$n_billers),
           " physicians\n",
           scales::comma(sum(cohort_table$n_physician_years)),
           " physician-years, ", scales::comma(cohort_row$n_services),
           " services"), "white"
  ) |>
    dplyr::bind_rows(specialty_boxes)
  log_step("Cohort flow: ", sum(biller_totals$n_services),
           " services in, ", cohort_row$n_services, " kept", verbose = verbose)
  flow_boxes
}

#' @noRd
plot_cohort_flow <- function(cohort_table, biller_totals, verbose = TRUE,
                             plain_names = FALSE) {
  flow_boxes <- build_flow_boxes(cohort_table, biller_totals, verbose,
                                 plain_names)
  flow_lines <- tibble::tribble(
    ~x, ~y, ~xend, ~yend, ~has_arrow,
    5, 8.65, 5, 4.6, TRUE,
    5, 7.4, 7.25, 7.4, TRUE,
    5, 5.6, 7.25, 5.6, TRUE,
    5, 3.4, 5, 2.8, FALSE,
    1, 2.8, 9, 2.8, FALSE
  ) |>
    dplyr::bind_rows(tibble::tibble(
      x = c(1, 3, 5, 7, 9), y = 2.8, xend = c(1, 3, 5, 7, 9), yend = 2.25,
      has_arrow = TRUE
    ))
  arrow_head <- ggplot2::arrow(length = grid::unit(1.8, "mm"), type = "closed")
  log_step("Building the cohort flow figure", verbose = verbose)
  ggplot2::ggplot() +
    ggplot2::geom_segment(
      data = dplyr::filter(flow_lines, !.data$has_arrow),
      ggplot2::aes(.data$x, .data$y, xend = .data$xend, yend = .data$yend),
      color = ink[["secondary"]], linewidth = 0.4
    ) +
    ggplot2::geom_segment(
      data = dplyr::filter(flow_lines, .data$has_arrow),
      ggplot2::aes(.data$x, .data$y, xend = .data$xend, yend = .data$yend),
      color = ink[["secondary"]], linewidth = 0.4, arrow = arrow_head
    ) +
    ggplot2::geom_rect(
      data = flow_boxes,
      ggplot2::aes(xmin = .data$x - .data$w / 2, xmax = .data$x + .data$w / 2,
                   ymin = .data$y - .data$h / 2, ymax = .data$y + .data$h / 2,
                   fill = .data$fill),
      color = ink[["secondary"]], linewidth = 0.4
    ) +
    ggplot2::geom_text(
      data = flow_boxes,
      ggplot2::aes(.data$x, .data$y, label = .data$box_text),
      size = 2.75, lineheight = 1.05, color = ink[["primary"]]
    ) +
    ggplot2::scale_fill_identity() +
    ggplot2::coord_cartesian(xlim = c(0, 10), ylim = c(0.5, 9.8),
                             expand = FALSE) +
    ggplot2::theme_void() +
    ggplot2::theme(
      plot.background = ggplot2::element_rect(fill = "white", color = NA)
    )
}

#' @noRd
label_groups <- function(annual_volume) {
  annual_volume |>
    dplyr::mutate(
      group_label = dplyr::case_when(
        .data$specialty == "URPS (OB/GYN)" ~ names(group_colors)[1],
        .data$specialty == "URPS (urology)" ~ names(group_colors)[2],
        .data$specialty == "Urology" ~ names(group_colors)[3],
        TRUE ~ names(group_colors)[4]
      ),
      group_label = factor(.data$group_label, levels = names(group_colors))
    ) |>
    dplyr::summarise(
      n_services = sum(.data$n_services), n_surgeons = sum(.data$n_surgeons),
      .by = c("year", "group_label")
    )
}

#' @noRd
plot_annual_volume <- function(annual_volume, verbose = TRUE) {
  stacked_volume <- label_groups(annual_volume)
  yearly_totals <- stacked_volume |>
    dplyr::summarise(n_services = sum(.data$n_services), .by = "year")
  log_table(yearly_totals, "Volume figure totals", verbose)
  ggplot2::ggplot(stacked_volume,
                  ggplot2::aes(.data$year, .data$n_services)) +
    ggplot2::geom_col(
      ggplot2::aes(fill = .data$group_label),
      position = ggplot2::position_stack(reverse = TRUE),
      width = 0.72, color = "white", linewidth = 0.5
    ) +
    ggplot2::geom_text(
      data = yearly_totals,
      ggplot2::aes(label = scales::comma(.data$n_services)),
      vjust = -0.5, size = 2.7, color = ink[["primary"]]
    ) +
    ggplot2::scale_fill_manual(values = group_colors) +
    ggplot2::scale_x_continuous(breaks = 2013:2023, name = NULL) +
    ggplot2::scale_y_continuous(
      labels = scales::comma, name = "Observed services",
      expand = ggplot2::expansion(mult = c(0, 0.08))
    ) +
    ggplot2::guides(fill = ggplot2::guide_legend(nrow = 2, byrow = TRUE)) +
    figure_theme()
}

#' @noRd
plot_urps_share <- function(annual_volume, verbose = TRUE) {
  # 2024 was added after the main analysis, so it is drawn apart
  period_names <- c("Main analysis, 2013-2023", "Added later, 2024")
  yearly_share <- annual_volume |>
    dplyr::summarise(
      share_pct = 100 * sum(
        .data$n_services[.data$specialty %in% urps_specialties]
      ) / sum(.data$n_services), .by = "year"
    ) |>
    dplyr::mutate(period = ifelse(.data$year <= 2023, period_names[1],
                                  period_names[2]))
  log_table(yearly_share, "URPS share", verbose)
  ggplot2::ggplot(yearly_share,
                  ggplot2::aes(.data$year, .data$share_pct)) +
    ggplot2::geom_line(
      data = dplyr::filter(yearly_share, .data$year <= 2023),
      linewidth = 0.8, color = "#257de0"
    ) +
    ggplot2::geom_line(
      data = dplyr::filter(yearly_share, .data$year >= 2023),
      linewidth = 0.8, color = "#666666", linetype = "dashed"
    ) +
    ggplot2::geom_point(
      ggplot2::aes(color = .data$period, shape = .data$period), size = 2.6
    ) +
    ggplot2::geom_text(
      data = dplyr::filter(yearly_share, .data$year %in% c(2013, 2023, 2024)),
      ggplot2::aes(y = .data$share_pct + ifelse(.data$year == 2024, -5, 4.5),
                   label = sprintf("%.1f%%", .data$share_pct)),
      size = 3, color = ink[["primary"]]
    ) +
    ggplot2::scale_color_manual(
      values = stats::setNames(c("#257de0", "#666666"), period_names),
      breaks = period_names
    ) +
    ggplot2::scale_shape_manual(
      values = stats::setNames(c(16, 1), period_names), breaks = period_names
    ) +
    year_axis() +
    ggplot2::scale_y_continuous(
      limits = c(0, 100), expand = c(0, 0),
      labels = function(share) paste0(share, "%"),
      name = "URPS proportion of observed services"
    ) +
    figure_theme()
}

#' @noRd
plot_surgeons_and_gini <- function(annual_volume, annual_concentration,
                                   verbose = TRUE, plain_names = FALSE) {
  group_names <- if (plain_names) {
    c("Urogynecologists", "Generalists")
  } else {
    c("URPS", "Non-URPS")
  }
  surgeon_counts <- annual_volume |>
    dplyr::mutate(surgeon_group = ifelse(
      .data$specialty %in% urps_specialties, group_names[1], group_names[2]
    )) |>
    dplyr::summarise(n_surgeons = sum(.data$n_surgeons),
                     .by = c("year", "surgeon_group"))
  log_table(surgeon_counts, "Surgeon counts", verbose)
  surgeon_panel <- ggplot2::ggplot(
    surgeon_counts, ggplot2::aes(.data$year, .data$n_surgeons,
                                 color = .data$surgeon_group)
  ) +
    ggplot2::geom_line(linewidth = 0.8) +
    ggplot2::geom_point(size = 2) +
    ggplot2::scale_color_manual(
      values = stats::setNames(c("#257de0", "#00b894"), group_names),
      breaks = group_names
    ) +
    year_axis() +
    ggplot2::scale_y_continuous(limits = c(0, 450), expand = c(0, 0),
                                name = "Observable surgeons") +
    ggplot2::labs(title = "A. Surgeons") +
    ggplot2::guides(color = ggplot2::guide_legend(
      nrow = if (plain_names) 2 else 1
    )) +
    figure_theme()
  measure_panel <- function(measure_column, axis_name, upper_limit, title) {
    ggplot2::ggplot(
      annual_concentration,
      ggplot2::aes(.data$year, .data[[measure_column]])
    ) +
      ggplot2::geom_line(color = "#257de0", linewidth = 0.8) +
      ggplot2::geom_point(color = "#257de0", size = 2) +
      year_axis() +
      ggplot2::scale_y_continuous(limits = c(0, upper_limit),
                                  expand = c(0, 0), name = axis_name) +
      ggplot2::labs(title = title) +
      figure_theme()
  }
  patchwork::wrap_plots(
    surgeon_panel,
    measure_panel("gini", "Annual Gini coefficient", 0.5,
                  "B. Relative inequality"),
    measure_panel("effective_surgeons", "Effective number of surgeons", 620,
                  "C. Absolute concentration"),
    nrow = 1
  ) & ggplot2::theme(plot.title = ggplot2::element_text(
    size = 10, face = "bold"
  ))
}

#' @noRd
plot_ascertainment <- function(ascertainment, verbose = TRUE) {
  # 2024 was added after the main analysis, so it is drawn apart
  period_names <- c("Main analysis, 2013-2023", "Added later, 2024")
  capture_series <- ascertainment |>
    dplyr::mutate(
      captured_pct = .data$pct_national_services,
      period = ifelse(.data$year <= 2023, period_names[1], period_names[2])
    )
  log_step("Ascertainment figure: ", nrow(capture_series), " points",
           verbose = verbose)
  ggplot2::ggplot(capture_series,
                  ggplot2::aes(.data$year, .data$captured_pct)) +
    ggplot2::geom_line(
      data = dplyr::filter(capture_series, .data$year <= 2023),
      linewidth = 0.8, color = "#257de0"
    ) +
    ggplot2::geom_line(
      data = dplyr::filter(capture_series, .data$year >= 2023),
      linewidth = 0.8, color = "#666666", linetype = "dashed"
    ) +
    ggplot2::geom_point(
      ggplot2::aes(color = .data$period, shape = .data$period), size = 2.4
    ) +
    ggplot2::scale_color_manual(
      values = stats::setNames(c("#257de0", "#666666"), period_names),
      breaks = period_names
    ) +
    ggplot2::scale_shape_manual(
      values = stats::setNames(c(16, 1), period_names), breaks = period_names
    ) +
    year_axis() +
    ggplot2::scale_y_continuous(
      limits = c(0, 100), expand = c(0, 0),
      labels = function(share) paste0(share, "%"),
      name = "Cohort, % of national services"
    ) +
    figure_theme()
}
