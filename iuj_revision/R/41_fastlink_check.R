# Estimates how many of the paper's name matches are wrong, with fastLink,
# following FASTLINK_PLAN.md. It reads a saved match, changes no link and
# writes group totals only. Names stay on this computer.

clue_columns <- c("first_clue", "middle_clue", "place_clue", "timing_clue")
link_versions <- list(
  "Main" = list(clues = clue_columns, split = FALSE, dependent = FALSE),
  "Common surnames apart" = list(clues = clue_columns, split = TRUE,
                                 dependent = FALSE),
  "Without the middle initial" = list(
    clues = setdiff(clue_columns, "middle_clue"), split = FALSE,
    dependent = FALSE
  ),
  "Clues may depend on each other" = list(clues = clue_columns, split = FALSE,
                                          dependent = TRUE)
)

# ---- Pairs and their clues ----

#' @noRd
list_surnames <- function(name_rows, id_column) {
  # the whole surname, and each part of a double one with four letters or more
  whole <- dplyr::select(name_rows, dplyr::all_of(id_column),
                         surname = "last_key")
  parts <- name_rows |>
    dplyr::filter(stringr::str_detect(.data$last_words, " ")) |>
    split_surname("last_words") |>
    dplyr::select(dplyr::all_of(id_column), surname = "surname_part")
  dplyr::distinct(dplyr::bind_rows(whole, parts)) |>
    dplyr::filter(!is.na(.data$surname))
}

#' @noRd
grade_first_name <- function(used_first, used_middle, board_first,
                             short_names) {
  is_short_form <- paste(used_first, board_first) %in%
    c(paste(short_names$short_name, short_names$full_name),
      paste(short_names$full_name, short_names$short_name))
  is_middle <- dplyr::coalesce(nchar(used_middle) >= 3 &
                                 used_middle == board_first, FALSE)
  dplyr::case_when(
    used_first == board_first | is_short_form | is_middle ~ 2,
    substr(used_first, 1, 1) == substr(board_first, 1, 1) ~ 1,
    TRUE ~ 0
  )
}

#' @noRd
best_grade <- function(grades) {
  if (all(is.na(grades))) NA_real_ else max(grades, na.rm = TRUE)
}

#' @noRd
pair_by_surname <- function(matched, short_names) {
  used_names <- matched$surgeons$names |>
    dplyr::transmute(
      .data$npi, used_first = clean_name(.data$first_name),
      used_middle = clean_name(.data$middle_name),
      last_key = clean_name(.data$last_name),
      last_words = tidy_words(.data$last_name)
    ) |>
    dplyr::filter(!is.na(.data$used_first), !is.na(.data$last_key)) |>
    dplyr::distinct()
  same_surname <- list_surnames(used_names, "npi") |>
    dplyr::inner_join(list_surnames(matched$board_list, "board_id"),
                      by = "surname", relationship = "many-to-many") |>
    dplyr::distinct(.data$npi, .data$board_id)
  board_facts <- dplyr::select(
    matched$board_list, "board_id", "first_key", "middle_key", "board_city",
    "board_state", "certified_year", "is_urogynecologist", "last_key"
  ) |>
    dplyr::add_count(.data$last_key, name = "n_same_surname") |>
    dplyr::select(-"last_key")
  # the best of a surgeon's names and places counts, so nobody looks like a
  # wrong link only because they married or moved
  name_clues <- same_surname |>
    dplyr::left_join(dplyr::select(used_names, "npi", "used_first",
                                   "used_middle") |> dplyr::distinct(),
                     by = "npi", relationship = "many-to-many") |>
    dplyr::left_join(dplyr::select(board_facts, "board_id", "first_key",
                                   "middle_key"),
                     by = "board_id", relationship = "many-to-one") |>
    dplyr::mutate(
      first_clue = grade_first_name(.data$used_first, .data$used_middle,
                                    .data$first_key, short_names),
      middle_clue = 2 * (substr(.data$used_middle, 1, 1) ==
                           substr(.data$middle_key, 1, 1))
    ) |>
    dplyr::summarise(first_clue = max(.data$first_clue),
                     middle_clue = best_grade(.data$middle_clue),
                     .by = c("npi", "board_id"))
  places <- matched$surgeons$places |>
    dplyr::transmute(.data$npi, city = clean_name(.data$city),
                     state = stringr::str_to_upper(.data$state)) |>
    dplyr::filter(!is.na(.data$state))
  pairs <- name_clues |>
    dplyr::left_join(board_facts, by = "board_id",
                     relationship = "many-to-one") |>
    dplyr::left_join(
      dplyr::select(matched$surgeons$facts, "npi", "graduation_year"),
      by = "npi", relationship = "many-to-one"
    )
  years_after <- pairs$certified_year - pairs$graduation_year
  pairs |>
    dplyr::mutate(
      place_clue = dplyr::case_when(
        is.na(.data$board_state) | !.data$npi %in% places$npi ~ NA_real_,
        !is.na(.data$board_city) &
          paste(.data$npi, .data$board_city, .data$board_state) %in%
            paste(places$npi, places$city, places$state) ~ 2,
        paste(.data$npi, .data$board_state) %in%
          paste(places$npi, places$state) ~ 1,
        TRUE ~ 0
      ),
      timing_clue = 2 * (years_after >= 4 & years_after <= 16)
    )
}

# ---- fastLink ----

#' @noRd
order_patterns <- function(pairs, clues) {
  # fastLink gives its chances to a clue's levels in the order it meets them,
  # so the patterns are led by the lowest, middle and highest level of each
  patterns <- dplyr::count(pairs, dplyr::pick(dplyr::all_of(clues)),
                           name = "counts")
  levels_of <- purrr::map(clues, function(clue) {
    sort(unique(stats::na.omit(patterns[[clue]])))
  }) |>
    rlang::set_names(clues)
  keep <- purrr::map_lgl(levels_of, function(found) length(found) > 1)
  leading <- purrr::map(seq_len(3), function(place) {
    purrr::map(levels_of, function(found) found[min(place, length(found))])
  }) |>
    dplyr::bind_rows() |>
    dplyr::mutate(counts = 0)
  patterns <- dplyr::bind_rows(leading, patterns)
  as.data.frame(patterns[c(clues[keep], "counts")])
}

#' @noRd
measure_clues <- function(patterns, chances, clues) {
  # how often each level is seen in right and wrong pairs, after the fit
  purrr::map(clues, function(clue) {
    tibble::tibble(level = patterns[[clue]],
                   right = patterns$counts * chances,
                   wrong = patterns$counts * (1 - chances)) |>
      dplyr::filter(!is.na(.data$level)) |>
      dplyr::summarise(right = sum(.data$right), wrong = sum(.data$wrong),
                       .by = "level") |>
      dplyr::arrange(.data$level) |>
      dplyr::mutate(clue = clue,
                    pct_right = 100 * .data$right / sum(.data$right),
                    pct_wrong = 100 * .data$wrong / sum(.data$wrong))
  }) |>
    dplyr::bind_rows() |>
    dplyr::select("clue", "level", "pct_right", "pct_wrong")
}

#' @noRd
find_forced_clue <- function(clue_rates) {
  # fastLink sorts the levels: more common the higher they are in right pairs,
  # and the lower they are in wrong ones. Equal neighbors show it was forced
  forced <- clue_rates |>
    dplyr::filter(dplyr::n() == 3, .by = "clue") |>
    dplyr::summarise(
      is_forced = is.unsorted(.data$pct_right) |
        is.unsorted(rev(.data$pct_wrong)), .by = "clue"
    )
  forced$clue[forced$is_forced]
}

#' @noRd
two_levels <- function(level, clue) {
  # the same first letter counts as another name, the same state as the place
  dplyr::if_else(level == 1, if (clue == "first_clue") 0 else 2, level)
}

#' @noRd
muffle_rounding <- function(fit_call) {
  # inside fastLink a share of zero can round to just below zero, and its log
  # then warns; every other warning is passed on
  withCallingHandlers(fit_call, warning = function(raised) {
    if (identical(conditionMessage(raised), "NaNs produced")) {
      invokeRestart("muffleWarning")
    }
  })
}

#' @noRd
fit_pairs <- function(pairs, clues, dependent = FALSE, seed = 57288) {
  # a clue whose three levels don't rise as fastLink assumes gets two levels
  for (attempt in seq_len(length(clues) + 1)) {
    patterns <- order_patterns(pairs, clues)
    used_clues <- setdiff(names(patterns), "counts")
    set.seed(seed)
    fit_model <- if (dependent) fastLink::emlinklog else fastLink::emlinkMARmov
    fit_input <- if (dependent) {
      patterns[patterns$counts > 0, ]
    } else {
      patterns
    }
    old_options <- options(digits = getOption("digits"))
    utils::capture.output(fitted <- muffle_rounding(fit_model(
      fit_input, nobs.a = dplyr::n_distinct(pairs$npi),
      nobs.b = dplyr::n_distinct(pairs$board_id), p.m = 0.05
    )))
    options(old_options)
    chances <- as.numeric(fitted$zeta.j)
    clue_rates <- measure_clues(fit_input, chances, used_clues)
    forced <- if (dependent) character() else find_forced_clue(clue_rates)
    if (length(forced) == 0) break
    pairs <- dplyr::mutate(pairs, dplyr::across(
      dplyr::all_of(forced),
      function(level) two_levels(level, dplyr::cur_column())
    ))
  }
  pattern_key <- function(table_rows) {
    do.call(paste, table_rows[used_clues])
  }
  is_real <- fit_input$counts > 0
  assertthat::assert_that(
    !any(is.na(chances[is_real])),
    msg = "Stop. fastLink gave no chance for some pairs"
  )
  list(
    pairs = dplyr::mutate(pairs, pair_chance = chances[is_real][
      match(pattern_key(pairs), pattern_key(fit_input[is_real, ]))
    ]),
    clue_rates = clue_rates
  )
}

#' @noRd
share_one_surgeon <- function(pairs) {
  # one surgeon is at most one person on the list
  pairs |>
    dplyr::mutate(
      odds = pmin(.data$pair_chance, 1 - 1e-12) /
        (1 - pmin(.data$pair_chance, 1 - 1e-12)),
      chance = .data$odds / (1 + sum(.data$odds)), .by = "npi"
    ) |>
    dplyr::select(-"odds")
}

#' @noRd
score_version <- function(pairs, version) {
  parts <- if (version$split) {
    split(pairs, pairs$n_same_surname >= 20)
  } else {
    list(pairs)
  }
  fits <- purrr::map(parts, fit_pairs, clues = version$clues,
                     dependent = version$dependent)
  list(
    chances = share_one_surgeon(dplyr::bind_rows(purrr::map(fits, "pairs"))),
    clue_rates = dplyr::bind_rows(purrr::map(fits, "clue_rates"),
                                  .id = "part")
  )
}

# ---- What it says about the paper's links ----

#' @noRd
sum_links <- function(chances, matched) {
  surgeon_ids <- unique(matched$surgeons$facts$npi)
  links <- matched$board_list |>
    dplyr::filter(.data$old_npi %in% surgeon_ids) |>
    dplyr::transmute(npi = .data$old_npi, .data$board_id,
                     surgeon_group = ifelse(.data$is_urogynecologist,
                                            "Urogynecologists", "Generalists")
                     ) |>
    dplyr::left_join(dplyr::select(chances, "npi", "board_id", "chance"),
                     by = c("npi", "board_id"), relationship = "one-to-one")
  dplyr::bind_rows(dplyr::mutate(links, surgeon_group = "All"), links) |>
    dplyr::summarise(
      n_not_judged = as.character(mask_one_way(sum(is.na(.data$chance)))),
      n_links = sum(!is.na(.data$chance)),
      pct_expected_wrong = 100 * mean(1 - .data$chance, na.rm = TRUE),
      pct_chance_99 = 100 * mean(.data$chance >= 0.99, na.rm = TRUE),
      pct_chance_90 = 100 * mean(.data$chance >= 0.90, na.rm = TRUE),
      n_under_half = as.character(mask_one_way(
        sum(.data$chance < 0.5, na.rm = TRUE)
      )), .by = "surgeon_group"
    )
}

#' @noRd
sum_changes <- function(chances, matched) {
  surgeon_ids <- unique(matched$surgeons$facts$npi)
  old_links <- matched$board_list |>
    dplyr::filter(.data$old_npi %in% surgeon_ids) |>
    dplyr::select(npi = "old_npi", old_id = "board_id",
                  was_certified = "is_urogynecologist")
  by_surgeon <- chances |>
    dplyr::summarise(
      best_id = .data$board_id[which.max(.data$chance)],
      best_chance = max(.data$chance),
      certified_chance = sum(.data$chance[.data$is_urogynecologist]),
      .by = "npi"
    )
  judged <- tibble::tibble(npi = surgeon_ids) |>
    dplyr::left_join(old_links, by = "npi", relationship = "one-to-one") |>
    dplyr::left_join(by_surgeon, by = "npi", relationship = "one-to-one") |>
    dplyr::mutate(
      was_certified = dplyr::coalesce(.data$was_certified, FALSE),
      certified_chance = dplyr::coalesce(.data$certified_chance, 0),
      is_other = !is.na(.data$old_id) &
        dplyr::coalesce(.data$best_id != .data$old_id &
                          .data$best_chance >= 0.5, FALSE)
    )
  tibble::tibble(
    finding = c(
      "Surgeons with a link", "Another person is more likely than not",
      "Counted as general, more likely certified than not",
      "Counted as certified, more likely not certified",
      "Counted as general, expected number certified",
      "Counted as certified, expected number not certified"
    ),
    n = c(
      as.character(mask_one_way(c(
        sum(!is.na(judged$old_id)), sum(judged$is_other),
        sum(!judged$was_certified & judged$certified_chance >= 0.5),
        sum(judged$was_certified & judged$certified_chance < 0.5)
      ))),
      format(round(c(
        sum(judged$certified_chance[!judged$was_certified]),
        sum(1 - judged$certified_chance[judged$was_certified])
      ), 1), nsmall = 1, trim = TRUE)
    )
  )
}

#' @noRd
draw_rise <- function(chances, surgeon_ids, volume_rows, n_draws = 2000,
                      seed = 57288) {
  years <- range(volume_rows$puf_year)
  certified_chance <- chances |>
    dplyr::filter(.data$is_urogynecologist) |>
    dplyr::summarise(chance = sum(.data$chance), .by = "npi")
  # the urology board's list and surgeons outside the match keep their group
  is_drawn <- volume_rows$Rndrng_NPI %in% surgeon_ids &
    volume_rows$specialty_group %in% obgyn_groups
  drawn_ids <- sort(unique(volume_rows$Rndrng_NPI[is_drawn]))
  chance_of <- dplyr::coalesce(
    certified_chance$chance[match(drawn_ids, certified_chance$npi)], 0
  )
  set.seed(seed)
  is_certified <- matrix(
    stats::runif(length(drawn_ids) * n_draws) < chance_of,
    nrow = length(drawn_ids)
  )
  shares <- purrr::map(years, function(one_year) {
    in_year <- volume_rows$puf_year == one_year
    fixed <- sum(volume_rows$n_services[
      in_year & !is_drawn & volume_rows$specialty_group %in% urps_specialties
    ])
    their_slings <- tapply(volume_rows$n_services[in_year & is_drawn],
                           volume_rows$Rndrng_NPI[in_year & is_drawn], sum)
    slings <- dplyr::coalesce(as.numeric(their_slings[drawn_ids]), 0)
    100 * (fixed + colSums(is_certified * slings)) /
      sum(volume_rows$n_services[in_year])
  })
  rises <- shares[[2]] - shares[[1]]
  limits <- stats::quantile(rises, c(0.5, 0.025, 0.975), names = FALSE)
  tibble::tibble(
    rise_as_linked = diff(share_by_year(volume_rows, years)$pct),
    median = limits[1], low = limits[2], high = limits[3], n_draws = n_draws
  )
}

#' @noRd
sum_judged <- function(chances, judged) {
  judged |>
    dplyr::filter(.data$identity_outcome %in% c("confirmed", "incorrect")) |>
    dplyr::distinct(.data$npi, .data$board_id, .data$identity_outcome) |>
    dplyr::left_join(dplyr::select(chances, "npi", "board_id", "chance"),
                     by = c("npi", "board_id"), relationship = "one-to-one") |>
    dplyr::mutate(chance = dplyr::coalesce(.data$chance, 0)) |>
    dplyr::summarise(
      n_pairs = as.character(mask_one_way(dplyr::n())),
      # a median of a few pairs could point to one of them
      median_chance = ifelse(dplyr::n() < 11, NA_real_,
                             stats::median(.data$chance)),
      n_under_half = as.character(mask_one_way(sum(.data$chance < 0.5))),
      .by = "identity_outcome"
    )
}

#' @noRd
estimate_link_errors <- function(matched, short_names, volume_rows = NULL,
                                 judged = NULL, n_draws = 2000,
                                 verbose = TRUE) {
  assertthat::assert_that(
    is.list(matched), is.data.frame(matched$board_list),
    is.data.frame(short_names), assertthat::is.count(n_draws),
    assertthat::is.flag(verbose)
  )
  refuse_outcome(matched$surgeons)
  pairs <- pair_by_surname(matched, short_names)
  log_step("Pairs with the same surname: ", nrow(pairs), " for ",
           dplyr::n_distinct(pairs$npi), " of ",
           nrow(matched$surgeons$facts), " surgeons", verbose = verbose)
  by_version <- purrr::imap(link_versions, function(version, version_name) {
    log_step("fastLink, version: ", version_name, verbose = verbose)
    score_version(pairs, version)
  })
  over_versions <- function(make_table) {
    dplyr::bind_rows(purrr::map(by_version, function(one) {
      make_table(one$chances)
    }), .id = "version")
  }
  link_tables <- list(
    links = over_versions(function(chances) sum_links(chances, matched)),
    changes = over_versions(function(chances) sum_changes(chances, matched)),
    clues = dplyr::bind_rows(purrr::map(by_version, "clue_rates"),
                             .id = "version")
  )
  if (!is.null(volume_rows)) {
    link_tables$rise <- over_versions(function(chances) {
      draw_rise(chances, matched$surgeons$facts$npi, volume_rows, n_draws)
    })
  }
  if (!is.null(judged)) {
    link_tables$judged <- over_versions(function(chances) {
      sum_judged(chances, judged)
    })
  }
  link_tables
}

#' Estimate how many of the paper's name matches are wrong
#'
#' Reads the match saved by `run_npi_matching()`, asks fastLink how likely each
#' link is to be the same person, and writes group totals. No link changes, and
#' no name, provider number or single chance is saved or shown.
#'
#' @param private_folder Folder with `matched.rds` from the matching run, for
#'   example `work_private/npi_validation`. It is only read.
#' @param volume_rows The cohort, one row a surgeon and year, with
#'   `Rndrng_NPI`, `puf_year`, `n_services` and `specialty_group`. `NULL`
#'   leaves out the effect on the rise.
#' @param tables_folder Folder for the group totals.
#' @param n_draws Number of times every surgeon's group is drawn.
#' @param short_names File of common short first names.
#' @param verbose `TRUE` logs every step to the console.
#' @return Invisibly, a named list of tibbles: `links`, `changes`, `clues`,
#'   `rise` if `volume_rows` is given, and `judged` if people have judged
#'   links in the `calibration` folder.
#' @examples
#' \dontrun{
#' # Example 1: the links alone
#' run_fastlink_check(
#'   private_folder = "work_private/npi_validation", volume_rows = NULL,
#'   tables_folder = "tables_2024/fastlink", n_draws = 2000,
#'   short_names = "inputs/common_short_names.csv", verbose = TRUE
#' )$links
#' #>   version surgeon_group n_not_judged n_links pct_expected_wrong
#' #> 1 Main    All           <11              900                1.2
#'
#' # Example 2: also what it does to the rise from 2013 to 2023
#' cohort <- tibble::tibble(
#'   Rndrng_NPI = c("1", "1"), puf_year = c(2013, 2023),
#'   n_services = c(12, 15), specialty_group = "General OB/GYN"
#' )
#' run_fastlink_check(
#'   private_folder = "work_private/npi_validation", volume_rows = cohort,
#'   tables_folder = "tables_2024/fastlink", n_draws = 500,
#'   short_names = "inputs/common_short_names.csv", verbose = FALSE
#' )$rise
#' #>   version rise_as_linked median  low high n_draws
#' #> 1 Main                 0      0    0    0     500
#'
#' # Example 3: a folder without a saved match is refused
#' try(run_fastlink_check(
#'   private_folder = tempdir(), volume_rows = NULL,
#'   tables_folder = tempdir(), n_draws = 10,
#'   short_names = "inputs/common_short_names.csv", verbose = TRUE
#' ))
#' #> Error : Stop. There is no matched.rds. Do the matching run first.
#' }
#' @importFrom dplyr add_count bind_rows case_when coalesce count distinct
#'   filter inner_join left_join mutate select summarise transmute
#' @importFrom fastLink emlinkMARmov emlinklog
#' @importFrom purrr imap iwalk map
#' @importFrom readr cols read_csv
#' @importFrom tibble tibble
#' @export
run_fastlink_check <- function(private_folder, volume_rows = NULL,
                               tables_folder, n_draws = 2000,
                               short_names = "inputs/common_short_names.csv",
                               verbose = TRUE) {
  assertthat::assert_that(
    assertthat::is.string(private_folder), assertthat::is.string(tables_folder),
    assertthat::is.count(n_draws), assertthat::is.flag(verbose),
    is.null(volume_rows) || is.data.frame(volume_rows)
  )
  assertthat::assert_that(
    requireNamespace("fastLink", quietly = TRUE),
    msg = "Stop. The package fastLink isn't installed"
  )
  match_path <- file.path(private_folder, "matched.rds")
  assertthat::assert_that(
    file.exists(match_path),
    msg = "Stop. There is no matched.rds. Do the matching run first."
  )
  log_step("Inputs: ", match_path, ", tables to ", tables_folder, ", ",
           n_draws, " draws, fastLink ",
           as.character(utils::packageVersion("fastLink")), verbose = verbose)
  matched <- readRDS(match_path)$matched
  short_name_rows <- readr::read_csv(
    short_names, col_types = readr::cols(.default = readr::col_character())
  )
  ledger_path <- file.path(private_folder, "calibration",
                           "adjudication_ledger.csv")
  judged <- if (file.exists(ledger_path)) {
    log_step("Reading what people judged: ", ledger_path, verbose = verbose)
    readr::read_csv(ledger_path,
                    col_types = readr::cols(.default = "c")) |>
      dplyr::filter(!is.na(.data$npi), !is.na(.data$board_id)) |>
      dplyr::select("npi", "board_id", "identity_outcome")
  }
  link_tables <- estimate_link_errors(matched, short_name_rows, volume_rows,
                                      judged, n_draws, verbose)
  purrr::iwalk(link_tables, function(table_rows, table_name) {
    log_table(table_rows, table_name, verbose)
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
  })
  log_step("Finished. No link was changed", verbose = verbose)
  invisible(link_tables)
}
