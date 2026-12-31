# Written before R/22b_unequal_loss.R. All physicians here are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)

draw_listed_year <- function(year, kept_urogyn, kept_general, seed) {
  # the only cause here is lost patients: nobody stops doing slings
  set.seed(57288)
  n_each <- 1500
  groups <- rep(c("URPS (OB/GYN)", "Urology"), each = n_each)
  usual_volume <- stats::rgamma(2 * n_each, 2.5,
                                scale = rep(c(8, 5), each = n_each))
  set.seed(seed)
  kept <- rep(c(kept_urogyn, kept_general), each = n_each)
  tibble::tibble(
    Rndrng_NPI = as.character(seq_len(2 * n_each)), puf_year = year,
    Place_Of_Srvc = "F", specialty_group = groups,
    n_patients = as.numeric(stats::rpois(2 * n_each, usual_volume * kept)),
    n_services = n_patients
  ) |>
    dplyr::filter(n_patients >= 11)
}
equal_losses <- tibble::tibble(loss = c("Large", "Small"), kept = c(.7, .85))
toy_rows <- dplyr::bind_rows(draw_listed_year(2013, 1, 1, 1),
                             draw_listed_year(2023, .85, .5, 2))
toy_check <- check_unequal_loss(toy_rows, equal_losses, c(0, 13, 20), 52, 13,
                                2013, 2023, 20, 1, FALSE)

testthat::test_that("no difference gives the same answer as check 1", {
  earlier <- check_cut_off(toy_rows, equal_losses, 2013, 2023, 20, 1, FALSE)
  same_loss <- dplyr::filter(toy_check$rise, difference == 0)
  testthat::expect_equal(same_loss$predicted_rise, earlier$rise$predicted_rise)
  testthat::expect_equal(same_loss$pct_low, earlier$rise$pct_low)
  testthat::expect_equal(same_loss$pct_high, earlier$rise$pct_high)
})

testthat::test_that("a larger difference never explains less", {
  steps <- toy_check$rise |>
    dplyr::arrange(difference) |>
    dplyr::summarise(smallest_step = min(diff(predicted_rise)),
                     .by = c("loss", "approach"))
  testthat::expect_true(all(steps$smallest_step >= 0))
})

testthat::test_that("Hall of Shame: when lost patients are the whole cause", {
  # a check that misses this would wrongly clear Medicare Advantage
  needed <- dplyr::filter(toy_check$needed_loss, loss == "Small")
  testthat::expect_equal(needed$approach, c("Remove patients at random",
                                            "Fitted distribution"))
  testthat::expect_lt(abs(needed$needed_loss_pct[2] - 50), 5)
  testthat::expect_lt(abs(needed$needed_loss_pct[1] - 50), 12)
  implied <- toy_check$group_changes
  testthat::expect_lt(abs(implied$implied_change_pct[1] + 15), 4)
  testthat::expect_lt(abs(implied$implied_change_pct[2] + 50), 5)
})

testthat::test_that("the needed loss really gives the whole rise", {
  first_rows <- toy_rows |>
    add_surgeon_group() |>
    dplyr::filter(puf_year == 2013)
  one <- toy_check$needed_loss[toy_check$needed_loss$loss == "Large", ][1, ]
  share <- thinned_share(first_rows, ifelse(first_rows$is_urogynecologist, .7,
                                            1 - one$needed_loss_pct / 100))
  seen <- toy_rows |>
    add_surgeon_group() |>
    dplyr::filter(puf_year == 2023)
  testthat::expect_equal(
    share, percent_urogynecologist(seen$n_services, seen$is_urogynecologist),
    tolerance = 1e-4
  )
})

testthat::test_that("a Medicare Advantage share turns into the right loss", {
  # 52% and 65% in plans leaves 48 and 35 of 100: 35 / 48 of the patients
  testthat::expect_equal(kept_with_difference(.7, 52, 13), .7 * 35 / 48)
  testthat::expect_equal(implied_plan_share(.7, .7 * 35 / 48, 52), 65)
  testthat::expect_equal(implied_plan_share(.7, .7, 52), 52)
  testthat::expect_error(kept_with_difference(.7, 52, 48), "under 100")
})

testthat::test_that("no loss at all for urogynecologists is included", {
  none <- dplyr::filter(toy_check$needed_loss, loss == "None")
  testthat::expect_equal(none$urogynecologist_loss_pct, c(0, 0))
  testthat::expect_true(all(is.na(none$plan_share_needed)))
  small <- dplyr::filter(toy_check$needed_loss, loss == "Small")
  testthat::expect_true(all(none$needed_loss_pct < small$needed_loss_pct))
})

testthat::test_that("the tables hold no counts, names or provider numbers", {
  purrr::walk(toy_check[c("rise", "needed_loss", "group_changes", "reading")],
              function(one_table) {
                testthat::expect_false(any(grepl(
                  "npi|name|n_physicians|n_services", names(one_table),
                  ignore.case = TRUE
                )))
              })
})

testthat::test_that("the reading follows the plan's table", {
  testthat::expect_match(read_unequal_loss(5, 24), "little")
  testthat::expect_match(read_unequal_loss(76, 120), "most")
  testthat::expect_match(read_unequal_loss(20, 80), "part")
  testthat::expect_equal(nrow(toy_check$reading), 2)
})

testthat::test_that("bad input stops the check", {
  testthat::expect_error(
    check_unequal_loss(dplyr::bind_rows(toy_rows, toy_rows[1, ]), equal_losses,
                       c(0, 13), 52, 13, 2013, 2023, 5, 1, FALSE), "duplicate")
  testthat::expect_error(
    check_unequal_loss(toy_rows, equal_losses, c(0, 20), 52, 13, 2013, 2023, 5,
                       1, FALSE), "main difference")
  low_row <- toy_rows
  low_row$n_patients[1] <- 10
  testthat::expect_error(
    check_unequal_loss(low_row, equal_losses, c(0, 13), 52, 13, 2013, 2023, 5,
                       1, FALSE), "11 or more")
})

testthat::test_that("the run stops if the paper's numbers don't come back", {
  known <- tibble::tibble(loss = c("Large", "Small"), pct_of_rise = c(1, 2))
  testthat::expect_error(check_known_equal_loss(toy_check$rise, known),
                         "already in the paper")
  right <- toy_check$rise |>
    dplyr::filter(difference == 0, approach == cut_off_approaches[1]) |>
    dplyr::transmute(loss, pct_of_rise = round(pct_of_rise, 1))
  testthat::expect_true(check_known_equal_loss(toy_check$rise, right, FALSE))
})
