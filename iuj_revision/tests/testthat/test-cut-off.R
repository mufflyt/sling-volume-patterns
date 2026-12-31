# Written before the new checks in R/11. All physician rows are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[01].*\\.R$", full.names = TRUE), source)

make_sling_rows <- function(yearly_rows) {
  yearly_rows |>
    purrr::pmap(function(year, n_rows) {
      tibble::tibble(
        Rndrng_NPI = sprintf("%.0f", 1e9 + seq_len(n_rows)),
        puf_year = year, Place_Of_Srvc = "F",
        Rndrng_Prvdr_Type = rep_len(c("Urology", "Obstetrics & Gynecology"),
                                    n_rows),
        Tot_Srvcs = 11
      )
    }) |>
    dplyr::bind_rows()
}

testthat::test_that("Hall of Shame: a cut-off file cannot pass as complete", {
  shame_rows <- readr::read_csv(
    testthat::test_path("fixtures", "cut_off_file_hall_of_shame.csv"),
    show_col_types = FALSE
  )
  cms_counts <- dplyr::select(shame_rows, "year", "cms_sling_rows")
  cut_rows <- make_sling_rows(
    dplyr::transmute(shame_rows, year, n_rows = rows_in_file)
  )
  testthat::expect_error(check_against_cms(cut_rows, cms_counts, FALSE),
                         "2017: 376 rows, Medicare has 745")
  whole_rows <- make_sling_rows(
    dplyr::transmute(shame_rows, year, n_rows = cms_sling_rows)
  )
  cms_check <- check_against_cms(whole_rows, cms_counts, FALSE)
  testthat::expect_true(all(cms_check$rows_match))
  testthat::expect_equal(cms_check$rows_found, c(709, 745))
})

testthat::test_that("one row too many or a year with no benchmark also stops", {
  cms_counts <- tibble::tibble(year = 2013, cms_sling_rows = 10)
  testthat::expect_error(check_against_cms(
    make_sling_rows(tibble::tibble(year = 2013, n_rows = 11)), cms_counts,
    FALSE
  ), "11 rows, Medicare has 10")
  testthat::expect_error(check_against_cms(
    make_sling_rows(tibble::tibble(year = 2013:2014, n_rows = 10)), cms_counts,
    FALSE
  ), "2014")
})

testthat::test_that("urology rows and services are compared where known", {
  sling_rows <- make_sling_rows(tibble::tibble(year = 2018:2019, n_rows = 10))
  cms_counts <- tibble::tibble(
    year = 2018:2019, cms_sling_rows = 10, cms_urology_rows = c(5, NA),
    cms_urology_services = c(55, NA)
  )
  testthat::expect_true(all(
    check_against_cms(sling_rows, cms_counts, FALSE)$rows_match
  ))
  cms_counts$cms_urology_services[1] <- 60
  testthat::expect_error(check_against_cms(sling_rows, cms_counts, FALSE),
                         "urology")
})

testthat::test_that("the shipped Medicare counts cover every study year", {
  cms_counts <- read_cms_counts(
    testthat::test_path("..", "..", "inputs", "cms_sling_row_counts.csv"),
    FALSE
  )
  testthat::expect_equal(cms_counts$year, 2013:2024)
  testthat::expect_equal(cms_counts$cms_sling_rows[cms_counts$year == 2017],
                         745)
})

make_cohort <- function(seed = 57288) {
  set.seed(seed)
  tidyr::expand_grid(puf_year = 2017:2019, number = 1:400) |>
    dplyr::mutate(
      Rndrng_NPI = sprintf("%.0f", 1e9 + .data$number * 2e6),
      specialty_group = rep_len(c("Urology", "General OB/GYN",
                                  "URPS (OB/GYN)", "URPS (OB/GYN)", "Urology",
                                  "URPS (urology)", "URPS (OB/GYN)"),
                                dplyr::n()),
      annual_sling_count = 11 + stats::rpois(dplyr::n(), 7)
    )
}
summarise_as_published <- function(cohort_rows) {
  cohort_rows |>
    dplyr::summarise(n_services = sum(.data$annual_sling_count),
                     n_surgeons = dplyr::n_distinct(.data$Rndrng_NPI),
                     .by = c("puf_year", "specialty_group")) |>
    dplyr::rename(year = "puf_year", specialty = "specialty_group")
}

testthat::test_that("cutting the full file short brings back the short table", {
  cohort_rows <- make_cohort()
  short_rows <- dplyr::filter(cohort_rows, puf_year == 2017 | number <= 310)
  published <- summarise_as_published(short_rows)
  replayed <- replay_cut_off(cohort_rows, published, 2018:2019, FALSE)
  testthat::expect_equal(
    dplyr::arrange(replayed$short_volume, year, specialty),
    dplyr::arrange(published, year, specialty)
  )
  testthat::expect_equal(replayed$cut_offs$year, 2018:2019)
  testthat::expect_equal(replayed$cut_offs$surgeons_kept, c(310, 310))
  testthat::expect_equal(replayed$cut_offs$surgeons_in_full, c(400, 400))
  # no identifier may leave in the summary
  testthat::expect_false("Rndrng_NPI" %in% names(replayed$cut_offs))
})

testthat::test_that("a gap that is not a cut-off still fails at 2% and 3%", {
  cohort_rows <- make_cohort()
  # the same number of surgeons is missing, but all from one group
  uneven_rows <- cohort_rows |>
    dplyr::filter(puf_year == 2017 | specialty_group != "Urology" |
                    number <= 120)
  published <- summarise_as_published(uneven_rows)
  replayed <- replay_cut_off(cohort_rows, published, 2018:2019, FALSE)
  testthat::expect_false(measure_reproduction(
    replayed$short_volume, published, "uneven", 2, 3, FALSE
  )$passed)
})

testthat::test_that("a gap in 2013 to 2017 is never excused as a cut-off", {
  cohort_rows <- make_cohort()
  published <- summarise_as_published(
    dplyr::filter(cohort_rows, puf_year > 2017 | number <= 310)
  )
  replayed <- replay_cut_off(cohort_rows, published, 2018:2019, FALSE)
  testthat::expect_false(measure_reproduction(
    replayed$short_volume, published, "early gap", 2, 3, FALSE
  )$passed)
})

testthat::test_that("only 2013 to 2017 must match the published totals", {
  published <- tidyr::expand_grid(year = c(2017L, 2018L),
                                  specialty = c("Urology", "MIGS")) |>
    dplyr::mutate(n_services = 1000, n_surgeons = 50)
  as_rebuilt <- function(early_services, late_services) {
    published |>
      dplyr::transmute(
        Year = year, Specialty = specialty,
        `Total slings` = ifelse(year == 2017, early_services, late_services),
        `N providers` = 50
      )
  }
  comparison <- compare_with_published(as_rebuilt(1000, 1200), published, 2,
                                       2013:2017, FALSE)
  testthat::expect_equal(comparison$published_file_was_cut_off,
                         c(FALSE, FALSE, TRUE, TRUE))
  testthat::expect_equal(sum(comparison$services_difference), 400)
  testthat::expect_error(
    compare_with_published(as_rebuilt(1100, 1200), published, 2, 2013:2017,
                           FALSE), "2%"
  )
})
