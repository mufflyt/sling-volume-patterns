# Check 3 of FREE_CHECKS_PLAN.md: two people look up 100 physicians on the
# boards' public pages without seeing our answer. The sheets and the answer key
# have names or provider numbers, so they stay in the private folder.

hand_check_answers <- c("yes", "no", "unclear")

#' @noRd
pick_hand_check_sample <- function(volume_rows, n_per_group = 25,
                                   seed = 57288) {
  assertthat::assert_that(assertthat::is.count(n_per_group),
                          assertthat::is.number(seed))
  people <- volume_rows |>
    add_surgeon_group() |>
    dplyr::arrange(.data$Rndrng_NPI, .data$puf_year) |>
    dplyr::summarise(surgeon_group = dplyr::last(.data$surgeon_group),
                     .by = "Rndrng_NPI")
  group_sizes <- table(factor(people$surgeon_group, four_group_names))
  assertthat::assert_that(
    all(group_sizes >= n_per_group),
    msg = paste("Stop. A group has fewer than", n_per_group, "physicians")
  )
  set.seed(seed)
  people |>
    dplyr::slice_sample(n = n_per_group, by = "surgeon_group") |>
    dplyr::mutate(record_id = sample.int(dplyr::n())) |>
    dplyr::select("record_id", npi = "Rndrng_NPI", "surgeon_group") |>
    dplyr::arrange(.data$record_id)
}

#' Draw the physicians to look up by hand
#'
#' Draws the same number of physicians from each of the four groups and makes
#' two blank sheets in different orders. The sheets show name, place and
#' Medicare specialty, but not our group or a provider number. The answer key
#' is separate.
#'
#' @param volume_rows Tibble with `Rndrng_NPI`, `puf_year` and
#'   `specialty_group`. A physician's latest group is used.
#' @param provider_names Tibble with `npi`, `last_name`, `first_name`, `city`
#'   and `state`, at least for the physicians drawn.
#' @param n_per_group How many physicians to draw from each group.
#' @param seed Random seed. The same seed draws the same physicians.
#'
#' @return List of three tibbles: `reviewer_1` and `reviewer_2`, with empty
#'   columns `found`, `ever_certified`, `board`, `year_certified` and `notes`,
#'   and `answer_key`, with `record_id`, `npi` and `surgeon_group`.
#'
#' @importFrom assertthat assert_that is.count is.number
#' @importFrom dplyr slice_sample inner_join mutate transmute summarise arrange
#'
#' @examples
#' toy_rows <- tibble::tibble(
#'   Rndrng_NPI = as.character(1:40), puf_year = 2013L,
#'   specialty_group = rep(c("URPS (OB/GYN)", "URPS (urology)", "Urology",
#'                           "General OB/GYN"), each = 10)
#' )
#' toy_names <- tibble::tibble(
#'   npi = as.character(1:40), last_name = paste0("LAST", 1:40),
#'   first_name = "TEST", city = "DENVER", state = "CO"
#' )
#'
#' # Example 1: two from each group, eight in all
#' drawn <- draw_hand_check(volume_rows = toy_rows,
#'                          provider_names = toy_names, n_per_group = 2,
#'                          seed = 57288)
#' nrow(drawn$reviewer_1)
#' #> [1] 8
#'
#' # Example 2: the sheets never show our answer
#' "surgeon_group" %in% names(draw_hand_check(
#'   volume_rows = toy_rows, provider_names = toy_names, n_per_group = 5,
#'   seed = 1
#' )$reviewer_2)
#' #> [1] FALSE
#'
#' # Example 3: too few physicians in a group stops the draw
#' try(draw_hand_check(volume_rows = toy_rows, provider_names = toy_names,
#'                     n_per_group = 11, seed = 1))
#' #> Error : Stop. A group has fewer than 11 physicians
#' @export
draw_hand_check <- function(volume_rows, provider_names, n_per_group = 25,
                            seed = 57288) {
  assertthat::assert_that(is.data.frame(volume_rows),
                          is.data.frame(provider_names))
  answer_key <- pick_hand_check_sample(volume_rows, n_per_group, seed)
  named_people <- answer_key |>
    dplyr::inner_join(
      dplyr::select(provider_names, "npi", "last_name", "first_name", "city",
                    "state"),
      by = "npi", relationship = "one-to-one"
    )
  assertthat::assert_that(
    nrow(named_people) == nrow(answer_key),
    msg = paste("Stop. No name for", nrow(answer_key) - nrow(named_people),
                "of the physicians drawn")
  )
  blank_sheet <- named_people |>
    dplyr::transmute(
      .data$record_id, .data$last_name, .data$first_name, .data$city,
      .data$state,
      medicare_specialty = ifelse(
        .data$surgeon_group %in% four_group_names[2:3], "Urology",
        "Obstetrics & Gynecology"
      ),
      found = NA_character_, ever_certified = NA_character_,
      board = NA_character_, year_certified = NA_character_,
      notes = NA_character_
    )
  in_new_order <- function(sheet) {
    dplyr::slice(sheet, sample.int(nrow(sheet)))
  }
  list(reviewer_1 = in_new_order(blank_sheet),
       reviewer_2 = in_new_order(blank_sheet), answer_key = answer_key)
}

#' @noRd
check_hand_sheet <- function(sheet, answer_key, sheet_name) {
  assertthat::assert_that(is.data.frame(sheet))
  check_table(dplyr::select(sheet, "record_id"), "record_id", "record_id",
              sheet_name)
  assertthat::assert_that(
    setequal(sheet$record_id, answer_key$record_id),
    msg = paste("Stop.", sheet_name, "has other records than the answer key")
  )
  answers <- stringr::str_to_lower(stringr::str_squish(sheet$ever_certified))
  assertthat::assert_that(
    all(answers %in% hand_check_answers),
    msg = paste("Stop.", sheet_name, "has a row where ever_certified is not",
                "yes, no or unclear")
  )
  answers[match(answer_key$record_id, sheet$record_id)]
}

#' @noRd
calculate_kappa <- function(first_answers, second_answers) {
  answer_table <- table(factor(first_answers, hand_check_answers),
                        factor(second_answers, hand_check_answers))
  proportions <- answer_table / sum(answer_table)
  by_chance <- sum(rowSums(proportions) * colSums(proportions))
  if (by_chance == 1) return(NA_real_)
  (sum(diag(proportions)) - by_chance) / (1 - by_chance)
}

#' @noRd
settle_answers <- function(answer_key, first_answers, second_answers,
                           joint_answers) {
  needs_joint <- first_answers != second_answers | first_answers == "unclear"
  settled <- ifelse(needs_joint, NA_character_, first_answers)
  if (!is.null(joint_answers)) {
    assertthat::assert_that(is.data.frame(joint_answers),
                            !anyDuplicated(joint_answers$record_id))
    from_joint <- stringr::str_to_lower(stringr::str_squish(
      joint_answers$ever_certified[match(answer_key$record_id,
                                         joint_answers$record_id)]
    ))
    settled <- dplyr::coalesce(settled, from_joint)
  }
  absent_records <- answer_key$record_id[is.na(settled)]
  assertthat::assert_that(
    length(absent_records) == 0,
    msg = paste("Stop. These records need a joint answer:",
                paste(sort(absent_records), collapse = ", "))
  )
  assertthat::assert_that(
    all(settled %in% hand_check_answers),
    msg = "Stop. A joint answer is not yes, no or unclear"
  )
  settled
}

#' @noRd
count_matching_errors <- function(checked_people) {
  count_in <- function(people, checked_group) {
    interval <- stats::binom.test(sum(people$is_wrong),
                                  nrow(people))$conf.int
    tibble::tibble(
      checked_group = checked_group, n_checked = nrow(people),
      n_wrong = sum(people$is_wrong), wrong_pct = 100 * mean(people$is_wrong),
      low_pct = 100 * interval[1], high_pct = 100 * interval[2]
    )
  }
  assertthat::assert_that(
    all(four_group_names %in% checked_people$surgeon_group),
    msg = "Stop. A group has no physician with a clear answer"
  )
  dplyr::bind_rows(
    purrr::map(four_group_names, function(group_name) {
      count_in(dplyr::filter(checked_people,
                             .data$surgeon_group == group_name), group_name)
    }),
    count_in(dplyr::filter(checked_people, .data$counted_certified),
             "All urogynecologists"),
    count_in(dplyr::filter(checked_people, !.data$counted_certified),
             "All generalists")
  )
}

#' @noRd
correct_rise <- function(volume_rows, error_rates, first_year, last_year,
                         n_draws, seed) {
  # errors as common in both years and at every volume
  group_rates <- error_rates[match(four_group_names,
                                   error_rates$checked_group), ]
  services_in <- function(wanted_year) {
    year_rows <- dplyr::filter(add_surgeon_group(volume_rows),
                               .data$puf_year == wanted_year)
    purrr::map_dbl(four_group_names, function(group_name) {
      sum(year_rows$n_services[year_rows$surgeon_group == group_name])
    })
  }
  first_services <- services_in(first_year)
  last_services <- services_in(last_year)
  rise_with <- function(wrong_rates) {
    certified <- ifelse(seq_along(four_group_names) <= 2, 1 - wrong_rates,
                        wrong_rates)
    100 * (sum(last_services * certified) / sum(last_services) -
             sum(first_services * certified) / sum(first_services))
  }
  set.seed(seed)
  drawn_rises <- purrr::map_dbl(seq_len(n_draws), function(draw) {
    rise_with(stats::rbeta(
      length(four_group_names), group_rates$n_wrong + 0.5,
      group_rates$n_checked - group_rates$n_wrong + 0.5
    ))
  })
  tibble::tibble(
    observed_rise = rise_with(rep(0, length(four_group_names))),
    corrected_rise = stats::median(drawn_rises),
    low = stats::quantile(drawn_rises, .025, names = FALSE),
    high = stats::quantile(drawn_rises, .975, names = FALSE)
  )
}

#' Score the look-ups and correct the rise for matching errors
#'
#' Compares the two people who did the look-ups, counts how often the paper's
#' matching put a physician in the wrong place, and recalculates the rise with
#' those error rates. Physicians whose settled answer is "unclear" are left out
#' of the error rates and counted.
#'
#' @param reviewer_1,reviewer_2 The filled-in sheets from [draw_hand_check()],
#'   with "yes", "no" or "unclear" in `ever_certified` on every row.
#' @param joint_answers Tibble with `record_id` and `ever_certified` for rows
#'   where the two disagreed or were unclear, or `NULL` if there are none.
#' @param answer_key The answer key from [draw_hand_check()].
#' @param volume_rows Tibble with `Rndrng_NPI`, `puf_year`, `specialty_group`
#'   and `n_services`.
#' @param first_year,last_year The two years compared.
#' @param n_draws How many draws of the error rates for the interval.
#' @param seed Random seed, so the interval can be repeated.
#' @param verbose `TRUE` logs steps and tables to the console.
#'
#' @return List of four tibbles: `agreement`, `error_rates` (exact 95%
#'   intervals), `corrected_rise` in percentage points, and `reading`.
#'
#' @importFrom assertthat assert_that
#' @importFrom dplyr mutate filter bind_rows
#' @importFrom purrr map map_dbl
#' @importFrom stats binom.test rbeta quantile median
#' @importFrom stringr str_to_lower str_squish
#'
#' @examples
#' toy_rows <- tidyr::expand_grid(
#'   tibble::tibble(
#'     Rndrng_NPI = as.character(1:40),
#'     specialty_group = rep(c("URPS (OB/GYN)", "URPS (urology)", "Urology",
#'                             "General OB/GYN"), each = 10)
#'   ), puf_year = c(2013L, 2023L)
#' ) |>
#'   dplyr::mutate(n_services = ifelse(
#'     puf_year == 2023 & specialty_group == "Urology", 11, 20
#'   ))
#' toy_names <- tibble::tibble(
#'   npi = as.character(1:40), last_name = "A", first_name = "B",
#'   city = "DENVER", state = "CO"
#' )
#' drawn <- draw_hand_check(volume_rows = toy_rows,
#'                          provider_names = toy_names, n_per_group = 10,
#'                          seed = 1)
#' answers <- drawn$answer_key |>
#'   dplyr::transmute(record_id, ever_certified = ifelse(
#'     stringr::str_detect(surgeon_group, "^Urogyn"), "yes", "no"
#'   ))
#'
#' # Example 1: both people agree with the matching
#' score_hand_check(
#'   reviewer_1 = answers, reviewer_2 = answers, joint_answers = NULL,
#'   answer_key = drawn$answer_key, volume_rows = toy_rows,
#'   first_year = 2013, last_year = 2023, n_draws = 200, seed = 1,
#'   verbose = FALSE
#' )$agreement$pct_agreement
#' #> [1] 100
#'
#' # Example 2: they disagree on one, settled together
#' one_off <- dplyr::mutate(answers, ever_certified = ifelse(
#'   record_id == 1, "unclear", ever_certified
#' ))
#' score_hand_check(
#'   reviewer_1 = answers, reviewer_2 = one_off, joint_answers = answers[1, ],
#'   answer_key = drawn$answer_key, volume_rows = toy_rows,
#'   first_year = 2013, last_year = 2023, n_draws = 200, seed = 1,
#'   verbose = FALSE
#' )$agreement$pct_agreement
#' #> [1] 97.5
#'
#' # Example 3: the same disagreement left open stops the scoring
#' try(score_hand_check(
#'   reviewer_1 = answers, reviewer_2 = one_off, joint_answers = NULL,
#'   answer_key = drawn$answer_key, volume_rows = toy_rows,
#'   first_year = 2013, last_year = 2023, n_draws = 200, seed = 1,
#'   verbose = TRUE
#' ))
#' #> Error : Stop. These records need a joint answer: 1
#' @export
score_hand_check <- function(reviewer_1, reviewer_2, joint_answers = NULL,
                             answer_key, volume_rows, first_year = 2013,
                             last_year = 2023, n_draws = 10000, seed = 57288,
                             verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(is.data.frame(answer_key),
                          is.data.frame(volume_rows),
                          assertthat::is.count(n_draws))
  check_table(answer_key, c("record_id", "npi", "surgeon_group"), "record_id",
              "Answer key")
  first_answers <- check_hand_sheet(reviewer_1, answer_key, "Sheet 1")
  second_answers <- check_hand_sheet(reviewer_2, answer_key, "Sheet 2")
  log_step("Inputs: two sheets of ", nrow(answer_key), " physicians, ",
           NROW(joint_answers), " joint answers", verbose = verbose)
  settled <- settle_answers(answer_key, first_answers, second_answers,
                            joint_answers)
  agreement <- tibble::tibble(
    n_checked = nrow(answer_key),
    n_agreed = sum(first_answers == second_answers),
    pct_agreement = 100 * .data$n_agreed / .data$n_checked,
    kappa = calculate_kappa(first_answers, second_answers),
    n_left_unclear = sum(settled == "unclear")
  )
  log_table(agreement, "Agreement between the two people", verbose)
  error_rates <- answer_key |>
    dplyr::mutate(
      settled = settled,
      counted_certified = .data$surgeon_group %in% four_group_names[1:2],
      is_wrong = .data$counted_certified != (.data$settled == "yes")
    ) |>
    dplyr::filter(.data$settled != "unclear") |>
    count_matching_errors()
  log_table(error_rates, "Physicians in the wrong place", verbose)
  corrected_rise <- correct_rise(volume_rows, error_rates, first_year,
                                 last_year, n_draws, seed)
  log_table(corrected_rise, "The rise corrected for matching errors", verbose)
  pooled_wrong <- error_rates$n_wrong[error_rates$checked_group %in%
                                        c("All urogynecologists",
                                          "All generalists")]
  reading <- tibble::tibble(
    repair_matching = any(pooled_wrong > 5),
    reading = ifelse(corrected_rise$low > 0,
                     "Matching errors do not explain the rise",
                     "Matching errors could explain the rise")
  )
  log_table(reading, "Reading", verbose)
  list(agreement = agreement, error_rates = error_rates,
       corrected_rise = corrected_rise, reading = reading)
}
