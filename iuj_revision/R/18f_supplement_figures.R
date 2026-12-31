# Two figures for Appendix 15: where the rise came from (waterfall) and which
# pairs of patient losses could create it (heat map).

waterfall_colors <- c(total = "#5b6472", raises = "#1f77b4",
                      lowers = "#d1603d")
band_colors <- c("Under 0%" = "#e4e4e4", "0 to 49%" = "#cfe3f5",
                 "50 to 99%" = "#7fb0dc", "100% or more" = "#17508c")

#' @noRd
build_waterfall_steps <- function(sources, share_first, share_last,
                                  verbose = TRUE) {
  check_table(sources, c("version", "surgeon_group", "points"),
              c("version", "surgeon_group"), "Sources of the rise")
  wanted_order <- c("General urologists" = "Fewer general\nurologists",
                    "General OB/GYNs" = "Fewer general\nOB/GYNs",
                    "Urogynecologists, OB/GYN-trained" =
                      "More\nurogynecologists,\nOB/GYN-trained",
                    "Urogynecologists, urology-trained" =
                      "Fewer\nurogynecologists,\nurology-trained")
  inner_steps <- sources |>
    dplyr::filter(.data$version == "2013 against 2023") |>
    dplyr::arrange(match(.data$surgeon_group, names(wanted_order))) |>
    dplyr::transmute(
      step_label = unname(wanted_order[.data$surgeon_group]), .data$points,
      bar_end = share_first + cumsum(.data$points),
      bar_start = .data$bar_end - .data$points,
      kind = ifelse(.data$points >= 0, "raises", "lowers")
    )
  assertthat::assert_that(
    nrow(inner_steps) > 0,
    abs(utils::tail(inner_steps$bar_end, 1) - share_last) < 0.01,
    msg = "Stop. The sources do not add up to the last year's share."
  )
  waterfall_steps <- dplyr::bind_rows(
    tibble::tibble(step_label = "2013", points = NA_real_, bar_start = 0,
                   bar_end = share_first, kind = "total"),
    inner_steps,
    tibble::tibble(step_label = "2023", points = NA_real_, bar_start = 0,
                   bar_end = share_last, kind = "total")
  ) |>
    dplyr::mutate(position = dplyr::row_number())
  log_table(waterfall_steps, "Waterfall steps", verbose)
  waterfall_steps
}

#' @noRd
plot_waterfall <- function(waterfall_steps, lowest_shown = 50) {
  # the axis is cut, so the two totals are drawn as dots, not as bars
  changes <- dplyr::filter(waterfall_steps, .data$kind != "total") |>
    dplyr::mutate(change_label = paste0(
      ifelse(.data$points >= 0, "+", "\u2212"),
      scales::number(abs(.data$points), accuracy = 0.1), " points"
    ))
  totals <- dplyr::filter(waterfall_steps, .data$kind == "total")
  links <- waterfall_steps |>
    dplyr::mutate(next_position = dplyr::lead(.data$position)) |>
    dplyr::filter(!is.na(.data$next_position))
  ggplot2::ggplot(waterfall_steps, ggplot2::aes(.data$position)) +
    ggplot2::geom_segment(
      data = links,
      ggplot2::aes(x = .data$position + ifelse(.data$kind == "total", 0.12,
                                               0.33),
                   xend = .data$next_position -
                     ifelse(.data$next_position == nrow(waterfall_steps),
                            0.12, 0.33),
                   y = .data$bar_end, yend = .data$bar_end),
      color = ink[["secondary"]], linewidth = 0.3, linetype = "22"
    ) +
    ggplot2::geom_rect(
      data = changes,
      ggplot2::aes(xmin = .data$position - 0.33, xmax = .data$position + 0.33,
                   ymin = pmin(.data$bar_start, .data$bar_end),
                   ymax = pmax(.data$bar_start, .data$bar_end),
                   fill = .data$kind)
    ) +
    ggplot2::geom_point(data = totals, ggplot2::aes(y = .data$bar_end),
                        color = waterfall_colors[["total"]], size = 4) +
    ggplot2::geom_text(
      data = totals,
      ggplot2::aes(y = .data$bar_end + 1.7 * c(-1, 1), label = paste0(
        scales::number(.data$bar_end, accuracy = 0.1), "%"
      )), fontface = "bold", size = 3.8, color = ink[["primary"]]
    ) +
    ggplot2::geom_text(
      data = changes,
      ggplot2::aes(y = pmax(.data$bar_start, .data$bar_end) + 1.1,
                   label = .data$change_label),
      size = 3.2, color = ink[["primary"]]
    ) +
    ggplot2::scale_fill_manual(
      values = waterfall_colors[c("raises", "lowers")],
      breaks = c("raises", "lowers"),
      labels = c("Raised urogynecologists' proportion", "Lowered it")
    ) +
    ggplot2::scale_x_continuous(breaks = waterfall_steps$position,
                                labels = waterfall_steps$step_label,
                                name = NULL) +
    ggplot2::scale_y_continuous(
      limits = c(lowest_shown, 82), expand = c(0, 0),
      labels = scales::label_number(suffix = "%"),
      name = "Observed slings performed\nby urogynecologists"
    ) +
    figure_theme()
}

#' @noRd
build_grid_tiles <- function(loss_grid, verbose = TRUE) {
  check_table(loss_grid, c("urogynecologist_loss_pct", "generalist_loss_pct",
                           "pct_of_rise"),
              c("urogynecologist_loss_pct", "generalist_loss_pct"),
              "Grid of losses")
  n_pairs <- dplyr::n_distinct(loss_grid$urogynecologist_loss_pct) *
    dplyr::n_distinct(loss_grid$generalist_loss_pct)
  assertthat::assert_that(nrow(loss_grid) == n_pairs,
                          msg = "Stop. The grid needs every pair of losses.")
  grid_tiles <- loss_grid |>
    dplyr::mutate(band = cut(.data$pct_of_rise, c(-Inf, 0, 50, 100, Inf),
                             labels = names(band_colors), right = FALSE))
  log_table(dplyr::count(grid_tiles, .data$band), "Pairs in each band",
            verbose)
  grid_tiles
}

#' @noRd
plot_loss_grid <- function(loss_grid, verbose = TRUE) {
  grid_tiles <- build_grid_tiles(loss_grid, verbose)
  same_loss <- range(grid_tiles$generalist_loss_pct)
  ggplot2::ggplot(grid_tiles, ggplot2::aes(.data$urogynecologist_loss_pct,
                                           .data$generalist_loss_pct)) +
    ggplot2::geom_tile(ggplot2::aes(fill = .data$band), color = "white",
                       linewidth = 0.4) +
    ggplot2::annotate("segment", x = same_loss[1], y = same_loss[1],
                      xend = same_loss[2], yend = same_loss[2],
                      linetype = "22", linewidth = 0.5,
                      color = ink[["primary"]]) +
    ggplot2::annotate("label", x = 57, y = 52, label = "Equal losses",
                      size = 3, fill = "white", label.size = 0,
                      color = ink[["primary"]]) +
    ggplot2::scale_fill_manual(
      values = band_colors, drop = FALSE,
      name = "Percent of the 16.4-point\nincrease that this pair of\nlosses would create"
    ) +
    ggplot2::scale_x_continuous(
      breaks = seq(0, 70, 10), expand = c(0, 0),
      labels = scales::label_number(suffix = "%"),
      name = "Medicare patients lost by urogynecologists"
    ) +
    ggplot2::scale_y_continuous(
      breaks = seq(0, 70, 10), expand = c(0, 0),
      labels = scales::label_number(suffix = "%"),
      name = "Medicare patients lost by generalists"
    ) +
    ggplot2::coord_fixed() +
    figure_theme() +
    ggplot2::theme(legend.position = "right",
                   legend.title = ggplot2::element_text(size = 9),
                   panel.grid.major.y = ggplot2::element_blank())
}
