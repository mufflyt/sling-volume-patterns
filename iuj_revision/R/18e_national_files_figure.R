# Figure 4: slings by Medicare specialty in the national files, 2010 to 2023.
# These files include surgeons with few patients and start before
# certification. Urogynecologists are inside the specialty Medicare lists.

#' @noRd
national_colors <- c("Obstetrician-gynecologists" = "#b8336a",
                     "Urologists" = "#7048c8")

#' @noRd
build_national_series <- function(saved_shares, hidden_as = 5,
                                  verbose = TRUE) {
  assertthat::assert_that(is.data.frame(saved_shares),
                          assertthat::is.number(hidden_as))
  chosen_rows <- dplyr::filter(saved_shares, .data$hidden_as == !!hidden_as)
  assertthat::assert_that(
    identical(sort(as.integer(chosen_rows$year)), 2010:2023),
    msg = "Stop. The national counts need one row for every year, 2010 to 2023."
  )
  assertthat::assert_that(
    !anyNA(chosen_rows[c("urology_services", "obgyn_services")]),
    msg = "Stop. A national count is missing."
  )
  national_series <- chosen_rows |>
    dplyr::select("year", "hidden_as",
                  "Urologists" = "urology_services",
                  "Obstetrician-gynecologists" = "obgyn_services") |>
    tidyr::pivot_longer(c("Urologists", "Obstetrician-gynecologists"),
                        names_to = "specialty", values_to = "n_slings")
  log_step("National counts by specialty, hidden counts taken as ", hidden_as,
           ": ", nrow(national_series), " rows", verbose = verbose)
  national_series
}

#' @noRd
calculate_national_changes <- function(saved_shares, hidden_as = 5,
                                       verbose = TRUE) {
  national_series <- build_national_series(saved_shares, hidden_as, verbose)
  year_pairs <- tidyr::expand_grid(first_year = 2010:2022,
                                   last_year = 2011:2023) |>
    dplyr::filter(.data$first_year < .data$last_year)
  national_changes <- national_series |>
    dplyr::rename("first_year" = "year", "n_first" = "n_slings") |>
    dplyr::inner_join(year_pairs, by = "first_year",
                      relationship = "many-to-many") |>
    dplyr::inner_join(
      dplyr::select(national_series, "last_year" = "year", "specialty",
                    "n_last" = "n_slings"),
      by = c("last_year", "specialty"), relationship = "many-to-one"
    ) |>
    dplyr::mutate(pct_decrease = 100 * (1 - .data$n_last / .data$n_first))
  log_table(
    dplyr::filter(national_changes, .data$first_year == 2010,
                  .data$last_year %in% c(2012, 2023)),
    "Decrease in national slings", verbose
  )
  national_changes
}

#' @noRd
plot_national_slings <- function(saved_shares, verbose = TRUE) {
  national_series <- build_national_series(saved_shares, 5, verbose)
  events <- tibble::tribble(
    ~year, ~event_label, ~label_x, ~side,
    2011, "FDA mesh notice\nJuly 2011", 2010.9, 1,
    2013, "First urogynecology\ncertification, 2013", 2013.1, 0
  )
  shown_values <- national_series |>
    dplyr::filter(.data$year %in% c(2010, 2012, 2023)) |>
    dplyr::mutate(
      is_top = .data$specialty == "Obstetrician-gynecologists",
      side = dplyr::case_when(.data$year == 2010 ~ 1.15,
                              .data$year == 2023 ~ -0.15,
                              .data$is_top ~ 0.15, TRUE ~ 1.1),
      height = dplyr::case_when(.data$year == 2010 & .data$is_top ~
                                  .data$n_slings + 700,
                                .data$year != 2012 ~ .data$n_slings,
                                .data$is_top ~ .data$n_slings + 1600,
                                TRUE ~ .data$n_slings - 1100)
    )
  line_names <- tibble::tibble(
    year = 2017, specialty = names(national_colors),
    height = c(20700, 13100)
  )
  ggplot2::ggplot(national_series,
                  ggplot2::aes(.data$year, .data$n_slings,
                               color = .data$specialty)) +
    ggplot2::geom_vline(data = events,
                        ggplot2::aes(xintercept = .data$year),
                        color = ink[["secondary"]], linetype = "22",
                        linewidth = 0.4) +
    ggplot2::geom_text(
      data = events, ggplot2::aes(.data$label_x, 34700,
                                  label = .data$event_label,
                                  hjust = .data$side),
      inherit.aes = FALSE, vjust = 1, size = 2.8,
      lineheight = 0.95, color = ink[["secondary"]]
    ) +
    ggplot2::geom_line(linewidth = 0.8) +
    ggplot2::geom_point(size = 1.7) +
    ggplot2::geom_text(
      data = shown_values,
      ggplot2::aes(y = .data$height, label = scales::comma(.data$n_slings),
                   hjust = .data$side),
      size = 2.8, color = ink[["primary"]]
    ) +
    ggplot2::geom_text(
      data = line_names,
      ggplot2::aes(y = .data$height, label = .data$specialty),
      size = 3.1, fontface = "bold", show.legend = FALSE
    ) +
    ggplot2::scale_color_manual(values = national_colors, guide = "none") +
    ggplot2::scale_x_continuous(breaks = 2010:2023, name = NULL,
                                expand = ggplot2::expansion(add = 1.3)) +
    ggplot2::coord_cartesian(clip = "off") +
    ggplot2::scale_y_continuous(limits = c(0, 35000), expand = c(0, 0),
                                labels = scales::comma,
                                name = "Slings in Medicare claims per year") +
    figure_theme()
}
