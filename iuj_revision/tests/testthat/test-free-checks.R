# Written before R/22_cut_off_check.R, R/23_rise_split.R and R/24_hand_check.R.
# Follows FREE_CHECKS_PLAN.md. Every physician and name is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)

make_volume <- function(npi, year, specialty, patients, services = patients) {
  tibble::tibble(Rndrng_NPI = as.character(npi), puf_year = as.integer(year),
                 Place_Of_Srvc = "F", specialty_group = specialty,
                 n_patients = patients, n_services = services)
}

# 60 busy urogynecologists and 60 generalists close to the cut-off
start_rows <- dplyr::bind_rows(
  make_volume(1001:1060, 2013, "URPS (OB/GYN)", rep(c(20, 30, 40), 20)),
  make_volume(2001:2060, 2013, "Urology", rep(c(11, 12, 14), 20))
)

# ---- the cohort ------------------------------------------------------------
testthat::test_that("sling rows keep their patients and match the cohort", {
  sling_rows <- tibble::tibble(
    Rndrng_NPI = c("1", "1", "2", "9"), puf_year = 2013L,
    Place_Of_Srvc = c("F", "O", "F", "F"), Tot_Benes = c(12, 11, 20, 15),
    Tot_Srvcs = c(13, 11, 25, 15)
  )
  cohort_volume <- tibble::tibble(
    Rndrng_NPI = c("1", "2"), puf_year = 2013L,
    specialty_group = c("Urology", "URPS (OB/GYN)"),
    annual_sling_count = c(24, 25)
  )
  joined <- build_patient_rows(sling_rows, cohort_volume, c(2, 49), FALSE)
  testthat::expect_equal(nrow(joined), 3)
  testthat::expect_equal(sum(joined$n_services), 49)
  testthat::expect_equal(joined$surgeon_group[1], "General urologists")
  testthat::expect_error(
    build_patient_rows(sling_rows, cohort_volume, c(3, 49), FALSE),
    "already reported"
  )
  # services lost in the join must stop the run
  testthat::expect_error(build_patient_rows(
    sling_rows[-1, ], cohort_volume, NULL, FALSE
  ), "services")
})

testthat::test_that("Hall of Shame: a row under 11 patients stops", {
  testthat::expect_error(build_patient_rows(
    tibble::tibble(Rndrng_NPI = "1", puf_year = 2013L, Place_Of_Srvc = "F",
                   Tot_Benes = 9, Tot_Srvcs = 9),
    tibble::tibble(Rndrng_NPI = "1", puf_year = 2013L,
                   specialty_group = "Urology", annual_sling_count = 9),
    NULL, FALSE
  ), "11")
})

# ---- check 1: the cut-off ---------------------------------------------------
testthat::test_that("the exact expectation equals a simulation", {
  set.seed(1)
  drawn <- stats::rbinom(200000, 15, 0.8)
  testthat::expect_equal(expected_visible_patients(15, 0.8),
                         mean(drawn * (drawn >= 11)), tolerance = 0.01)
  testthat::expect_equal(expected_visible_patients(c(11, 40), 1), c(11, 40))
  testthat::expect_equal(expected_visible_patients(c(11, 40), 0), c(0, 0))
})

testthat::test_that("no loss of patients gives no rise, in all three ways", {
  start_rows <- add_surgeon_group(start_rows)
  no_loss <- predict_visible_share(start_rows, 1)
  true_share <- 100 * 1800 / (1800 + 740)
  testthat::expect_equal(no_loss$share,
                         rep(true_share, 3), tolerance = 1e-6)
})

testthat::test_that("an equal loss raises the share of the busier group", {
  start_rows <- add_surgeon_group(start_rows)
  after_loss <- predict_visible_share(start_rows, 0.7)
  testthat::expect_true(all(after_loss$share > 100 * 1800 / 2540))
  testthat::expect_equal(after_loss$approach, cut_off_approaches)
  # 11 / 0.7 = 15.7, so nobody in the second group could stay visible
  testthat::expect_equal(after_loss$share[3], 100)
})

testthat::test_that("groups with the same volumes do not shift", {
  same_volumes <- dplyr::bind_rows(
    make_volume(1:60, 2013, "URPS (OB/GYN)", rep(c(11, 15, 30), 20)),
    make_volume(101:160, 2013, "Urology", rep(c(11, 15, 30), 20))
  ) |>
    add_surgeon_group()
  testthat::expect_equal(predict_visible_share(same_volumes, 0.6)$share,
                         rep(50, 3), tolerance = 1e-6)
})

testthat::test_that("the fitted distribution finds a known change", {
  set.seed(57288)
  everyone <- stats::rnbinom(20000, size = 2, mu = 15)
  counted <- everyone[everyone >= 11]
  fewer <- stats::rnbinom(400000, size = 2, mu = 15 * 0.7)
  before <- stats::rnbinom(400000, size = 2, mu = 15)
  true_ratio <- sum(fewer[fewer >= 11]) / sum(before[before >= 11])
  testthat::expect_equal(fitted_visible_ratio(counted, 0.7), true_ratio,
                         tolerance = 0.03)
  # everyone at one volume: the fit must still return a proportion
  one_volume <- fitted_visible_ratio(rep(12, 30), 0.7)
  testthat::expect_true(one_volume >= 0 && one_volume <= 1)
})

two_year_rows <- dplyr::bind_rows(
  start_rows,
  make_volume(1001:1060, 2023, "URPS (OB/GYN)", rep(c(20, 30, 40), 20)),
  make_volume(2001:2020, 2023, "Urology", 12)
)
toy_losses <- tibble::tibble(loss = c("National sling patients",
                                      "Women with fee-for-service Part B"),
                             kept = c(0.95, 0.99))

testthat::test_that("the cut-off check compares with the rise that was seen", {
  checked <- check_cut_off(two_year_rows, toy_losses, 2013, 2023, 50, 57288,
                           FALSE)
  main_row <- checked$rise[1, ]
  observed_rise <- 100 * (1800 / (1800 + 240) - 1800 / 2540)
  testthat::expect_equal(main_row$observed_rise, observed_rise)
  testthat::expect_equal(nrow(checked$rise), 6)
  testthat::expect_equal(main_row$pct_of_rise,
                         100 * main_row$predicted_rise / observed_rise)
  testthat::expect_true(all(checked$rise$pct_low <= checked$rise$pct_high))
  # the loss it reports as enough really gives the whole rise
  enough <- predict_visible_share(
    add_surgeon_group(start_rows), 1 - checked$needed_loss$loss_needed_pct / 100
  )$share[1]
  testthat::expect_equal(enough, 100 * 1800 / 2040, tolerance = 1e-4)
  # the same seed gives the same table
  testthat::expect_equal(
    check_cut_off(two_year_rows, toy_losses, 2013, 2023, 50, 57288, FALSE),
    checked
  )
})

testthat::test_that("the reading follows the plan", {
  testthat::expect_match(read_cut_off(5, 20), "little")
  testthat::expect_match(read_cut_off(80, 120), "most")
  testthat::expect_match(read_cut_off(20, 40), "part")
  testthat::expect_match(read_cut_off(-3, 26), "part")
})

testthat::test_that("the national losses are the ones in the plan", {
  losses <- read_national_losses(
    testthat::test_path("..", "..", "tables",
                        "table_s1_ascertainment_by_year.csv"), 2013, 2023, FALSE
  )
  testthat::expect_equal(round(100 * (1 - losses$kept), 1), c(31.4, 14.7))
})

# ---- check 2: the split -----------------------------------------------------
split_rows <- dplyr::bind_rows(
  # stays, does more
  make_volume("1", 2013, "URPS (OB/GYN)", 20), 
  make_volume("1", 2023, "URPS (OB/GYN)", 30),
  # leaves
  make_volume("2", 2013, "Urology", 40),
  # joins
  make_volume("3", 2023, "URPS (urology)", 15),
  # stays and does less
  make_volume("4", 2013, "General OB/GYN", 40),
  make_volume("4", 2023, "General OB/GYN", 20),
  # certified in between
  make_volume("5", 2013, "General OB/GYN", 20),
  make_volume("5", 2023, "URPS (OB/GYN)", 20)
)

testthat::test_that("the parts add up to the rise exactly", {
  parts <- split_rise(split_rows, 2013, 2023, 20, 57288, FALSE)
  first_share <- 100 * 20 / 120
  last_share <- 100 * 65 / 85
  testthat::expect_equal(sum(parts$points), last_share - first_share)
  part_of <- function(group, part) {
    parts$points[parts$surgeon_group == group & parts$part == part]
  }
  testthat::expect_gt(part_of("General urologists", "No longer observed"), 0)
  testthat::expect_gt(
    part_of("Urogynecologists, urology-trained", "Newly observed"), 0
  )
  testthat::expect_gt(
    part_of("General OB/GYNs", "Observed in both years"), 0
  )
  testthat::expect_gt(sum(parts$points[parts$part == "Changed group"]), 0)
})

testthat::test_that("a surgeon who changes nothing adds only what totals do", {
  steady <- dplyr::bind_rows(
    make_volume("1", c(2013, 2023), "URPS (OB/GYN)", 20),
    make_volume("2", c(2013, 2023), "Urology", 20)
  )
  parts <- split_rise(steady, 2013, 2023, 5, 1, FALSE)
  testthat::expect_equal(sum(abs(parts$points)), 0)
})

testthat::test_that("two years at each end can be put together", {
  pooled <- dplyr::bind_rows(
    make_volume("1", c(2013, 2014, 2022, 2023), "URPS (OB/GYN)", 20),
    make_volume("2", 2014, "Urology", 20), make_volume("2", 2022, "Urology", 11)
  )
  parts <- split_rise(pooled, 2013:2014, 2022:2023, 5, 1, FALSE)
  testthat::expect_equal(sum(parts$points),
                         100 * 40 / 51 - 100 * 40 / 60)
  testthat::expect_equal(unique(parts$part), "Observed in both years")
})

testthat::test_that("Hall of Shame: counts under 11 never get out", {
  hidden <- split_rise(split_rows, 2013, 2023, 5, 1, FALSE) |>
    hide_split_counts()
  testthat::expect_true(all(hidden$n_physicians == "hidden"))
  enough <- tibble::tibble(
    surgeon_group = "General urologists",
    part = c("No longer observed", "Newly observed", "Observed in both years"),
    n_physicians = c(100, 8, 40), points = 1
  )
  # one small count hides the whole group, or subtraction would show it
  testthat::expect_true(all(hide_split_counts(enough)$n_physicians ==
                              "hidden"))
  shown <- hide_split_counts(dplyr::mutate(enough, n_physicians = 11:13))
  testthat::expect_equal(shown$n_physicians, c("11", "12", "13"))
})

testthat::test_that("certification counts only from its year", {
  dated <- apply_certification_dates(
    split_rows, tibble::tibble(npi = c("1", "5"), cert_year = c(2013L, 2019L)),
    90, FALSE
  )
  testthat::expect_true(dated$date_check$can_be_read)
  physician_5 <- dplyr::filter(dated$volume_rows, .data$Rndrng_NPI == "5")
  testthat::expect_equal(physician_5$specialty_group,
                         c("General OB/GYN", "URPS (OB/GYN)"))
  late <- apply_certification_dates(
    split_rows, tibble::tibble(npi = "1", cert_year = 2018L), 90, FALSE
  )
  testthat::expect_equal(late$volume_rows$specialty_group[1], "General OB/GYN")
  testthat::expect_false(late$date_check$can_be_read)
  # the urology board has no dates, so nothing changes there
  testthat::expect_equal(late$volume_rows$specialty_group[4], "URPS (urology)")
})

testthat::test_that("Hall of Shame: a date never makes a urogynecologist", {
  # rosters with dates list people the paper's roster does not
  dated <- apply_certification_dates(
    split_rows, tibble::tibble(npi = c("1", "4", "5"), cert_year = 2013L), 90,
    FALSE
  )
  physician_4 <- dplyr::filter(dated$volume_rows, .data$Rndrng_NPI == "4")
  testthat::expect_equal(unique(physician_4$specialty_group), "General OB/GYN")
})

testthat::test_that("a main source needs over half and a clear interval", {
  toy_parts <- tibble::tibble(
    surgeon_group = c("A", "B"), part = "No longer observed",
    points = c(6, 4), low = c(3, 1), high = c(9, 7)
  )
  testthat::expect_match(read_split(toy_parts), "A")
  testthat::expect_match(
    read_split(dplyr::mutate(toy_parts, points = c(5, 5))), "No single part"
  )
  testthat::expect_match(
    read_split(dplyr::mutate(toy_parts, low = c(-1, 1))), "No single part"
  )
})

testthat::test_that("Hall of Shame: every large part is named, largest first", {
  # the first real run named only the first of three parts over half
  offsetting <- tibble::tibble(
    surgeon_group = c("Joined", "Left", "Small"), part = "Newly observed",
    points = c(10.1, 15.5, -9.2), low = c(8, 13, -11), high = c(12, 18, -7)
  )
  reading <- read_split(offsetting)
  testthat::expect_match(reading, "Left newly observed; Joined newly observed")
  testthat::expect_no_match(reading, "Small")
})

# ---- check 3: the hand check ------------------------------------------------
hand_rows <- dplyr::bind_rows(
  make_volume(1001:1040, 2013, "URPS (OB/GYN)", 20),
  make_volume(2001:2040, 2013, "URPS (urology)", 20),
  make_volume(3001:3040, 2013, "Urology", 20),
  make_volume(4001:4040, 2013, "General OB/GYN", 20)
)
hand_names <- tibble::tibble(
  npi = unique(hand_rows$Rndrng_NPI), last_name = paste0("LAST", npi),
  first_name = "TEST", city = "TESTVILLE", state = "CO"
)

testthat::test_that("the sample is stratified, repeatable and blind", {
  drawn <- draw_hand_check(hand_rows, hand_names, 25, 57288)
  testthat::expect_equal(nrow(drawn$answer_key), 100)
  testthat::expect_true(all(table(drawn$answer_key$surgeon_group) == 25))
  testthat::expect_equal(anyDuplicated(drawn$answer_key$npi), 0)
  # no provider number, group or roster on the sheets
  testthat::expect_false(any(c("npi", "surgeon_group") %in%
                               names(drawn$reviewer_1)))
  testthat::expect_setequal(drawn$reviewer_1$record_id,
                            drawn$reviewer_2$record_id)
  testthat::expect_false(identical(drawn$reviewer_1$record_id,
                                   drawn$reviewer_2$record_id))
  testthat::expect_equal(draw_hand_check(hand_rows, hand_names, 25, 57288),
                         drawn)
})

testthat::test_that("Hall of Shame: the record number gives nothing away", {
  drawn <- draw_hand_check(hand_rows, hand_names, 25, 57288)
  in_order <- drawn$answer_key[order(drawn$answer_key$record_id), ]
  runs <- rle(in_order$surgeon_group)$lengths
  testthat::expect_gt(length(runs), 40)
})

testthat::test_that("missing names or too few physicians stop the draw", {
  testthat::expect_error(draw_hand_check(hand_rows, hand_names[-1, ], 40, 1),
                         "name")
  testthat::expect_error(draw_hand_check(hand_rows, hand_names, 41, 1),
                         "fewer than 41")
})

fill_sheet <- function(sheet, answer_key, wrong_ids = integer()) {
  sheet |>
    dplyr::left_join(answer_key, by = "record_id") |>
    dplyr::mutate(
      found = "yes",
      truly = .data$surgeon_group %in% four_group_names[1:2],
      ever_certified = ifelse(xor(.data$truly,
                                  .data$record_id %in% wrong_ids),
                              "yes", "no")
    ) |>
    dplyr::select(dplyr::all_of(names(sheet)))
}

testthat::test_that("perfect look-ups leave the rise as it was", {
  drawn <- draw_hand_check(hand_rows, hand_names, 25, 57288)
  first <- fill_sheet(drawn$reviewer_1, drawn$answer_key)
  second <- fill_sheet(drawn$reviewer_2, drawn$answer_key)
  scored <- score_hand_check(first, second, NULL, drawn$answer_key,
                             two_year_rows, 2013, 2023, 500, 57288, FALSE)
  testthat::expect_equal(scored$agreement$pct_agreement, 100)
  testthat::expect_equal(scored$agreement$kappa, 1)
  by_group <- dplyr::filter(scored$error_rates, .data$n_checked == 25)
  testthat::expect_equal(by_group$n_wrong, rep(0, 4))
  testthat::expect_equal(round(by_group$high_pct, 1), rep(13.7, 4))
  testthat::expect_true(scored$corrected_rise$low <=
                          scored$corrected_rise$corrected_rise)
  testthat::expect_false(scored$reading$repair_matching)
})

testthat::test_that("kappa and the error rates match a hand calculation", {
  # 2 by 2: both yes 45, both no 45, one yes 10 -> po .9, pe .5, kappa .8
  first <- rep(c("yes", "no", "yes", "no"), c(45, 45, 5, 5))
  second <- rep(c("yes", "no", "no", "yes"), c(45, 45, 5, 5))
  testthat::expect_equal(calculate_kappa(first, second), 0.8)
})

testthat::test_that("a disagreement needs a joint answer", {
  drawn <- draw_hand_check(hand_rows, hand_names, 25, 57288)
  wrong_id <- drawn$answer_key$record_id[1]
  first <- fill_sheet(drawn$reviewer_1, drawn$answer_key, wrong_id)
  second <- fill_sheet(drawn$reviewer_2, drawn$answer_key)
  testthat::expect_error(
    score_hand_check(first, second, NULL, drawn$answer_key, two_year_rows,
                     2013, 2023, 50, 1, FALSE), "joint answer"
  )
  joint <- tibble::tibble(record_id = wrong_id, ever_certified = "no")
  scored <- score_hand_check(first, second, joint, drawn$answer_key,
                             two_year_rows, 2013, 2023, 50, 1, FALSE)
  testthat::expect_equal(scored$agreement$pct_agreement, 99)
})

testthat::test_that("more than 5 of 50 wrong asks for a repair", {
  drawn <- draw_hand_check(hand_rows, hand_names, 25, 57288)
  generalist_ids <- dplyr::filter(
    drawn$answer_key, .data$surgeon_group == "General urologists"
  )$record_id[1:6]
  scored <- score_hand_check(
    fill_sheet(drawn$reviewer_1, drawn$answer_key, generalist_ids),
    fill_sheet(drawn$reviewer_2, drawn$answer_key, generalist_ids),
    NULL, drawn$answer_key, two_year_rows, 2013, 2023, 50, 1, FALSE
  )
  testthat::expect_true(scored$reading$repair_matching)
})

testthat::test_that("Hall of Shame: blank or misspelled answers stop", {
  drawn <- draw_hand_check(hand_rows, hand_names, 25, 57288)
  first <- fill_sheet(drawn$reviewer_1, drawn$answer_key)
  second <- fill_sheet(drawn$reviewer_2, drawn$answer_key)
  first$ever_certified[3] <- NA
  testthat::expect_error(
    score_hand_check(first, second, NULL, drawn$answer_key, two_year_rows,
                     2013, 2023, 50, 1, FALSE), "yes, no or unclear"
  )
})
