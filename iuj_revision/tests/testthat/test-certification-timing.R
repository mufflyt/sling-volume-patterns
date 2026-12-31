# Written before R/34_certification_timing.R. Follows
# CERTIFICATION_TIMING_PLAN.md. Every physician is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)

toy_rows <- tibble::tribble(
  ~Rndrng_NPI, ~puf_year, ~specialty_group, ~n_services,
  "1", 2016L, "URPS (OB/GYN)", 20, "1", 2023L, "URPS (OB/GYN)", 20,
  "2", 2016L, "URPS (OB/GYN)", 20, "2", 2023L, "URPS (OB/GYN)", 20,
  "3", 2016L, "URPS (urology)", 20, "3", 2023L, "URPS (urology)", 20,
  "4", 2016L, "Urology", 20, "5", 2016L, "General OB/GYN", 20
)
toy_years <- tibble::tibble(npi = c("1", "2"), cert_year = c(2013L, 2023L))
urology_totals <- tibble::tibble(year = 2013:2014, n_certificates = c(30, 10))

testthat::test_that("the national totals add up to those in the plan", {
  totals <- read_urology_totals(testthat::test_path(
    "..", "..", "inputs", "urology_certificates_by_year.csv"
  ), FALSE)
  testthat::expect_equal(sum(totals$n_certificates), 371)
  testthat::expect_equal(sum(totals$n_certificates[totals$year <= 2015]), 283)
})

testthat::test_that("each certified person appears once, and unknown stays NA", {
  people <- list_certified_people(toy_rows, toy_years)
  testthat::expect_equal(people$npi, c("1", "2", "3"))
  testthat::expect_equal(people$cert_year, c(2013, 2023, NA))
  testthat::expect_equal(people$board, c("OB/GYN", "OB/GYN", "Urology"))
})

testthat::test_that("the three rules start in the right year", {
  # 2 is certified in 2023; 3 has no year
  is_uro <- function(rule, unknown) {
    timed <- apply_timing_rule(toy_rows, toy_people_years(unknown), rule)
    timed$specialty_group %in% four_group_specialties[1:2]
  }
  toy_people_years <- function(unknown) {
    fill_unknown_years(list_certified_people(toy_rows, toy_years), unknown,
                       urology_totals)
  }
  fixed <- rep(c(TRUE, FALSE), c(6, 2))
  testthat::expect_equal(is_uro("fixed", "earliest"), fixed)
  testthat::expect_equal(is_uro("same_year", "earliest"),
                         c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE, FALSE, FALSE))
  testthat::expect_equal(is_uro("next_year", "earliest"),
                         c(TRUE, TRUE, FALSE, FALSE, TRUE, TRUE, FALSE, FALSE))
  testthat::expect_equal(is_uro("same_year", "latest"),
                         c(TRUE, TRUE, FALSE, TRUE, FALSE, FALSE, FALSE, FALSE))
})

testthat::test_that("before certification, people go to their own specialty", {
  people <- fill_unknown_years(list_certified_people(toy_rows, toy_years),
                               "latest", urology_totals)
  timed <- apply_timing_rule(toy_rows, people, "same_year")
  testthat::expect_equal(timed$specialty_group[3], "General OB/GYN")
  testthat::expect_equal(timed$specialty_group[5], "Urology")
  # nobody and no service is lost
  testthat::expect_equal(timed$n_services, toy_rows$n_services)
})

testthat::test_that("Hall of Shame: the first-full-year rule gives 0% in 2013", {
  # first certificates came in 2013, so the first-full-year rule gives 0%
  rows_2013 <- dplyr::mutate(toy_rows[c(1, 3, 5, 7, 8), ], puf_year = 2013L)
  people <- fill_unknown_years(list_certified_people(rows_2013, toy_years),
                               "earliest", urology_totals)
  timed <- apply_timing_rule(rows_2013, people, "next_year")
  testthat::expect_false(any(timed$specialty_group %in%
                               four_group_specialties[1:2]))
})

testthat::test_that("drawn years come only from the totals and known years", {
  many <- tibble::tibble(
    Rndrng_NPI = as.character(1:4000), puf_year = 2016L, n_services = 11,
    specialty_group = rep(four_group_specialties[1:2], 2000)
  )
  known <- tibble::tibble(npi = as.character(seq(1, 1999, 2)),
                          cert_year = rep(c(2013L, 2019L), 500))
  set.seed(57288)
  drawn <- fill_unknown_years(list_certified_people(many, known), "drawn",
                              urology_totals)
  testthat::expect_false(anyNA(drawn$cert_year))
  testthat::expect_setequal(
    drawn$cert_year[drawn$board == "OB/GYN"], c(2013, 2019)
  )
  testthat::expect_equal(
    mean(drawn$cert_year[drawn$board == "Urology"] == 2013), .75,
    tolerance = .05
  )
  # a known year is never drawn again
  testthat::expect_equal(drawn$cert_year[match(known$npi, drawn$npi)],
                         known$cert_year)
})

testthat::test_that("yearly shares and changes are right by hand", {
  timing <- check_certification_timing(
    toy_rows, toy_years, urology_totals, start_years = 2016, last_year = 2023,
    n_resamples = 20, seed = 1, verbose = FALSE
  )
  share_in <- function(wanted_rule, wanted_unknown, year) {
    dplyr::filter(timing$yearly_share, .data$rule == timing_rules[wanted_rule],
                  .data$unknown_years == timing_unknown[wanted_unknown],
                  .data$year == !!year)$pct_urogynecologist
  }
  testthat::expect_equal(share_in("fixed", "none", 2016), 60)
  testthat::expect_equal(share_in("same_year", "earliest", 2016), 40)
  testthat::expect_equal(share_in("same_year", "earliest", 2023), 100)
  testthat::expect_equal(share_in("next_year", "latest", 2016), 20)
  testthat::expect_equal(nrow(timing$change), 7)
  testthat::expect_equal(timing$change$change[1], 40)
  testthat::expect_true(all(timing$change$low <= timing$change$high))
  # the sources add up to the change in the same version
  sums <- dplyr::summarise(timing$sources, total = sum(.data$points),
                           .by = c("rule", "unknown_years"))
  both <- dplyr::inner_join(sums, timing$change,
                            by = c("rule", "unknown_years"))
  testthat::expect_equal(nrow(both), 5)
  testthat::expect_equal(both$total, both$change)
})

testthat::test_that("the reading follows the plan", {
  rows_with <- function(low) {
    tibble::tibble(unknown_years = timing_unknown[
      c("none", "earliest", "drawn", "latest", "earliest", "drawn",
        "latest")
    ], from = 2016, low = low)
  }
  testthat::expect_match(read_timing(rows_with(rep(1, 7)), 2016), "doesn't")
  testthat::expect_match(
    read_timing(rows_with(c(1, 1, 1, -1, 1, 1, -1)), 2016), "unless"
  )
  testthat::expect_match(
    read_timing(rows_with(c(1, 1, -1, 1, 1, 1, 1)), 2016), "after 2016 depends"
  )
})

testthat::test_that("Hall of Shame: later certificates leave the certified", {
  traced <- tibble::tibble(
    Rndrng_NPI = as.character(1:5), training = c(rep("OB/GYN", 4), "Urology"),
    is_urogynecologist = c(TRUE, TRUE, TRUE, FALSE, TRUE)
  )
  years <- tibble::tibble(npi = c("1", "2"), cert_year = c(2014L, 2018L))
  versions <- split_status_2014(traced, years, 2014)
  testthat::expect_equal(names(versions), followup_versions)
  testthat::expect_equal(versions[[1]]$is_urogynecologist,
                         c(TRUE, TRUE, TRUE, FALSE))
  # 2 was certified in 2018; 3 has no year
  testthat::expect_equal(versions[[2]]$Rndrng_NPI, c("1", "2", "4"))
  testthat::expect_equal(versions[[2]]$is_urogynecologist,
                         c(TRUE, FALSE, FALSE))
  testthat::expect_equal(versions[[3]]$is_urogynecologist,
                         c(TRUE, FALSE, TRUE, FALSE))
  testthat::expect_equal(versions[[4]]$is_urogynecologist,
                         c(TRUE, FALSE, FALSE, FALSE))
})

testthat::test_that("the follow-up ratio finds a known difference", {
  set.seed(57288)
  traced <- tibble::tibble(
    Rndrng_NPI = as.character(1:800), training = "OB/GYN",
    is_urogynecologist = rep(c(TRUE, FALSE), 400),
    baseline_volume = stats::runif(800, 11, 60),
    kept_visible = stats::runif(800) <
      ifelse(rep(c(TRUE, FALSE), 400), .6, .3)
  )
  years <- tibble::tibble(npi = as.character(seq(1, 799, 2)),
                          cert_year = 2013L)
  ratios <- compare_status_2014(traced, years, 2014, FALSE)
  testthat::expect_equal(nrow(ratios), 4)
  testthat::expect_equal(ratios$risk_ratio, rep(2, 4), tolerance = .2)
  testthat::expect_match(read_followup_timing(ratios), "doesn't come from")
  testthat::expect_false(any(c("n_visible", "n_physicians") %in%
                               names(ratios)))
})

testthat::test_that("years given by the urology board are used, once each", {
  years_path <- tempfile(fileext = ".csv")
  readr::write_csv(tibble::tibble(npi = "3", cert_year = 2020), years_path)
  added <- add_urology_years(toy_years, years_path, FALSE)
  testthat::expect_equal(added$cert_year[added$npi == "3"], 2020)
  testthat::expect_equal(add_urology_years(toy_years, NA_character_, FALSE),
                         toy_years)
  readr::write_csv(tibble::tibble(npi = c("3", "3"), cert_year = 2020:2021),
                   years_path)
  testthat::expect_error(add_urology_years(toy_years, years_path, FALSE),
                         "duplicate")
  # the year of the first urology certificate is not a urogynecology year
  readr::write_csv(tibble::tibble(npi = "3", cert_year = 1998), years_path)
  testthat::expect_error(add_urology_years(toy_years, years_path, FALSE),
                         "before 2013")
})
