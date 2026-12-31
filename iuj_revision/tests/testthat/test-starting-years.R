# Written before R/17_starting_years.R. All physicians are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)

make_starters <- function(n_each = 2500, true_ratio = 1, seed = 57288) {
  # being seen in both starting years triples the chance of being seen later,
  # and it is far more common among urogynecologists
  set.seed(seed)
  tibble::tibble(
    Rndrng_NPI = as.character(seq_len(2 * n_each)),
    is_urogynecologist = rep(c(TRUE, FALSE), each = n_each),
    training = rep(c("OB/GYN", "Urology"), n_each),
    baseline_volume = 11 + stats::rpois(2 * n_each, 6),
    baseline_years_seen = 1L + stats::rbinom(
      2 * n_each, 1, ifelse(is_urogynecologist, 0.85, 0.25)
    ),
    years_since_graduation = stats::runif(2 * n_each, 5, 40),
    sex = sample(c("Female", "Male"), 2 * n_each, TRUE),
    certified_by_baseline = ifelse(is_urogynecologist & training == "OB/GYN",
                                   TRUE, NA),
    kept_visible = stats::runif(2 * n_each) <
      ifelse(baseline_years_seen == 2, 0.45, 0.15) *
        ifelse(is_urogynecologist, true_ratio, 1)
  )
}
pick_ratio <- function(ratio_rows, wanted_model, wanted = "Everyone") {
  dplyr::filter(ratio_rows, comparison == wanted, model == wanted_model)
}

testthat::test_that("Hall of Shame: both years count after a change of group", {
  toy_volume <- tibble::tribble(
    ~Rndrng_NPI, ~puf_year, ~specialty_group, ~annual_sling_count,
    "1001", 2013L, "Urology", 11, "1001", 2014L, "URPS (urology)", 13,
    "1002", 2014L, "URPS (OB/GYN)", 20, "1002", 2015L, "URPS (OB/GYN)", 20,
    "1003", 2013L, "General OB/GYN", 14, "1003", 2014L, "General OB/GYN", 14
  )
  traced <- define_traced_groups(toy_volume, 2013:2014, 2022:2023, FALSE)
  testthat::expect_equal(traced$Rndrng_NPI, c("1001", "1002", "1003"))
  # 1001 is a generalist once, but was seen in both years
  testthat::expect_equal(traced$baseline_years_seen, c(2L, 1L, 2L))
  testthat::expect_equal(traced$baseline_volume[1], 11)
})

testthat::test_that("a gap made by steadier starters goes away", {
  ratios <- fit_starting_years(make_starters(), 0.95, FALSE)
  testthat::expect_gt(pick_ratio(ratios, "Baseline volume")$conf_low, 1.2)
  purrr::walk(c("Volume and years seen", "Seen in both years, volume"),
              function(wanted_model) {
                adjusted <- pick_ratio(ratios, wanted_model)
                testthat::expect_lt(adjusted$conf_low, 1)
                testthat::expect_gt(adjusted$conf_high, 1)
              })
})

testthat::test_that("a true difference is recovered", {
  ratios <- fit_starting_years(make_starters(5000, 1.6), 0.95, FALSE)
  adjusted <- pick_ratio(ratios, "Volume and years seen")
  testthat::expect_lt(abs(adjusted$risk_ratio - 1.6), 0.15)
  both_years <- pick_ratio(ratios, "Seen in both years, volume")
  testthat::expect_lt(abs(both_years$risk_ratio - 1.6), 0.15)
})

testthat::test_that("each model uses the right physicians", {
  starters <- make_starters(400)
  ratios <- fit_starting_years(starters, 0.95, FALSE)
  testthat::expect_equal(
    pick_ratio(ratios, "Volume and years seen")$n_physicians, 800
  )
  testthat::expect_equal(
    pick_ratio(ratios, "Seen in both years, volume")$n_physicians,
    sum(starters$baseline_years_seen == 2)
  )
  testthat::expect_setequal(
    unique(ratios$comparison),
    c("Everyone", "Certified by 2014, trained in OB/GYN")
  )
  # one kind of starter only: nothing to adjust for, so no model, not an error
  same_start <- dplyr::mutate(starters, baseline_years_seen = 2L)
  no_model <- pick_ratio(fit_starting_years(same_start, 0.95, FALSE),
                         "Volume and years seen")
  testthat::expect_true(is.na(no_model$risk_ratio))
  testthat::expect_error(
    fit_starting_years(dplyr::mutate(starters, baseline_years_seen = 0L),
                       0.95, FALSE), "1 or 2"
  )
})

testthat::test_that("counts add up and small ones are hidden", {
  starters <- make_starters(600)
  counts <- count_starting_years(starters)
  testthat::expect_equal(nrow(counts), 4)
  testthat::expect_equal(sum(as.numeric(counts$n_physicians)), 1200)
  few <- count_starting_years(make_starters(30))
  shown <- suppressWarnings(as.numeric(c(few$n_visible, few$n_not_visible)))
  testthat::expect_true(all(is.na(shown) | shown == 0 | shown >= 11))
  testthat::expect_true(any(few$pct_visible == "hidden"))
})

testthat::test_that("the reading follows the rule fixed in advance", {
  make_ratio <- function(low_adjusted, low_both) {
    tibble::tibble(comparison = "Everyone",
                   model = c("Volume and years seen",
                             "Seen in both years, volume"),
                   conf_low = c(low_adjusted, low_both))
  }
  testthat::expect_match(read_starting_years(make_ratio(1.3, 1.2))$reading,
                         "^The difference remains")
  testthat::expect_match(read_starting_years(make_ratio(1.3, 0.9))$reading,
                         "may explain part")
  testthat::expect_match(read_starting_years(make_ratio(0.9, NA))$reading,
                         "may explain part")
})

testthat::test_that("a changed main result stops the run", {
  main_ratio <- tibble::tibble(
    comparison = "Everyone", outcome = "Slings visible again",
    model = "Baseline volume", risk_ratio = 2.381, conf_low = 1.918,
    conf_high = 2.957
  )
  testthat::expect_silent(
    check_known_ratio(main_ratio, c(2.38, 1.92, 2.96), FALSE)
  )
  testthat::expect_error(
    check_known_ratio(main_ratio, c(2.5, 1.92, 2.96), FALSE),
    "already reported"
  )
})
