# Judging the looked-up matches: four outcomes, an honest denominator, and a
# ledger that accounts for every case. All names and numbers are made up.

purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)

page <- "https://www.hospital.example/doctor"
make_lookups <- function(n_cases = 4) {
  tibble::tibble(
    case = seq_len(n_cases), looked_up_on = "2026-12-29", n_searches = "2",
    n_pages = "1", result = c("nothing usable", rep("page saved", n_cases - 1)),
    reason = c("the site refused", rep(NA, n_cases - 1))
  )
}
make_pages <- function(n_cases = 4) {
  tibble::tibble(case = 2:n_cases, source_address = page,
                 read_on = "2026-12-29", what_it_says = "Identity: a name")
}
make_sites <- function(decision = "used") {
  tibble::tibble(site = "hospital.example", checked_on = "2026-12-29",
                 decision = decision, reason = "terms read")
}

testthat::test_that("every case is accounted for, found or not", {
  lookups <- make_lookups()
  pages <- check_evidence(make_pages())
  testthat::expect_equal(nrow(check_lookups(lookups, pages, 1:4)), 4)
  testthat::expect_error(check_lookups(lookups[-1, ], pages, 1:4),
                         "1 case isn't in lookups.csv")
  testthat::expect_error(check_lookups(rbind(lookups, lookups[1, ]), pages,
                                       1:4), "more than one row")
  testthat::expect_error(check_lookups(lookups, pages, 1:3), "wasn't drawn")
  # Hall of Shame: a failed look-up that doesn't say why
  silent <- dplyr::mutate(lookups, reason = NA)
  testthat::expect_error(check_lookups(silent, pages, 1:4), "no reason")
  testthat::expect_error(check_lookups(lookups, pages[-1, ], 1:4),
                         "no row in evidence.csv")
  # Hall of Shame, December 29: two cases kept the pages that were read and
  # don't name the surgeon. They are nothing usable, and the pages stay
  extra <- rbind(pages, dplyr::mutate(pages[1, ], case = 1L))
  testthat::expect_equal(nrow(check_lookups(lookups, extra, 1:4)), 4)
  testthat::expect_error(check_lookups(lookups, dplyr::filter(
    extra, .data$case != 2), 1:4), "no row in evidence.csv")
  # the same effort for every case
  testthat::expect_error(
    check_lookups(dplyr::mutate(lookups, n_searches = "5"), pages, 1:4),
    "four searches"
  )
  testthat::expect_error(
    check_lookups(dplyr::mutate(lookups, looked_up_on = "today"), pages, 1:4),
    "date"
  )
})

testthat::test_that("a page counts only if its site was cleared", {
  pages <- check_evidence(make_pages())
  testthat::expect_silent(check_used_sites(pages, make_sites()))
  testthat::expect_error(check_used_sites(pages, make_sites("SKIPPED")),
                         "skipped or set aside")
  testthat::expect_error(check_used_sites(pages, make_sites("set aside")),
                         "skipped or set aside")
  testthat::expect_error(
    check_used_sites(pages, dplyr::mutate(make_sites(), site = "x.example")),
    "terms weren't checked"
  )
  # one name for a site covers its www page, and not a look-alike
  testthat::expect_error(
    check_used_sites(pages, dplyr::mutate(make_sites(), site = "l.example")),
    "terms weren't checked"
  )
})

testthat::test_that("Hall of Shame: the closest site's decision counts", {
  pages_at <- function(host) check_evidence(tibble::tibble(
    case = 2, source_address = paste0("https://", host, "/doctor"),
    read_on = "2026-12-29", what_it_says = "Identity: a name"
  ))
  sites_of <- function(site, decision) tibble::tibble(site, decision,
                                                      reason = "terms read")
  # the hospital's main site refused, and its own directory allowed the visit
  own_directory <- sites_of(c("hospital.example", "doctors.hospital.example"),
                            c("SET ASIDE", "USE"))
  testthat::expect_silent(
    check_used_sites(pages_at("doctors.hospital.example"), own_directory))
  testthat::expect_error(
    check_used_sites(pages_at("www.hospital.example"), own_directory),
    "skipped or set aside")
  testthat::expect_error(
    check_used_sites(pages_at("other.hospital.example"), own_directory),
    "skipped or set aside")
  # a site cell can hold words, and a host in brackets is only a remark
  with_words <- sites_of(
    c("www.hospital.example (doctors.hospital.example is apart)",
      "https://doctors.hospital.example/find - directory"),
    c("USE", "NOT USED"))
  testthat::expect_silent(
    check_used_sites(pages_at("www.hospital.example"), with_words))
  testthat::expect_error(
    check_used_sites(pages_at("doctors.hospital.example"), with_words),
    "marked not used")
  # two helpers decided the same site differently
  testthat::expect_error(
    check_used_sites(pages_at("hospital.example"),
                     sites_of(rep("hospital.example", 2), c("USE", "SKIP"))),
    "two decisions")
  # a site cell that names no site clears nothing
  testthat::expect_error(
    check_used_sites(pages_at("hospital.example"), sites_of("a hospital",
                                                            "USE")),
    "terms weren't checked")
})

make_key <- function() {
  # case 1 has two listed people, case 3 has none
  tibble::tibble(case = c(1L, 1L, 2L, 3L), candidate = c("A", "B", "A", "A"),
                 npi = c("n1", "n1", "n2", "n3"),
                 board_id = c("b1", "b2", "b3", NA))
}
make_judged <- function(outcomes = c("confirmed", "incorrect", "ambiguous", NA),
                        source = page) {
  dplyr::transmute(
    make_key(), .data$case, .data$candidate, identity_outcome = outcomes,
    identity_source = source, specialty_shown = "Urogynecology",
    specialty_source = source, certificate_shown = "not shown",
    certificate_source = NA_character_, explanation = "what agrees"
  )
}
judge_pages <- check_evidence(tibble::tibble(
  case = 1:3, source_address = page, read_on = "2026-12-29",
  what_it_says = "Identity: a name"
))

testthat::test_that("a judgment needs an outcome, a saved page and a reason", {
  read_it <- function(sheet) {
    read_adjudication(sheet, make_key(), judge_pages, "Sheet 1")
  }
  judged <- read_it(make_judged())
  testthat::expect_equal(judged$identity_outcome,
                         c("confirmed", "incorrect", "ambiguous", NA))
  testthat::expect_equal(unique(judged$specialty_shown), "urogynecology")
  testthat::expect_error(
    read_it(make_judged(c("yes", "incorrect", "ambiguous", NA))), "not one of"
  )
  testthat::expect_error(
    read_it(make_judged(c(NA, "incorrect", "ambiguous", NA))), "not one of"
  )
  testthat::expect_error(
    read_it(make_judged(source = "https://elsewhere.example")),
    "isn't in evidence.csv"
  )
  testthat::expect_error(
    read_it(dplyr::mutate(make_judged(), explanation = NA)), "explanation"
  )
  # one surgeon can't be two listed people
  testthat::expect_error(
    read_it(make_judged(c("confirmed", "confirmed", "ambiguous", NA))),
    "two listed people"
  )
  testthat::expect_error(
    read_it(make_judged(c("confirmed", "ambiguous", "ambiguous", NA))),
    "must then be incorrect"
  )
  # a certificate needs its own page
  testthat::expect_error(
    read_it(dplyr::mutate(make_judged(), certificate_shown = "urogynecology")),
    "certificate"
  )
})

testthat::test_that("the match's own files can't confirm it", {
  board_page <- "https://www.abog.org/verify"
  board_pages <- check_evidence(tibble::tibble(
    case = 1:3, source_address = board_page, read_on = "2026-12-29",
    what_it_says = "Certificate: urogynecology"
  ))
  testthat::expect_error(
    read_adjudication(make_judged(source = board_page), make_key(),
                      board_pages, "Sheet 1"), "alone"
  )
  # the board's own site may still show a certificate
  shown <- make_judged(c("ambiguous", "ambiguous", "ambiguous", NA),
                       source = NA_character_) |>
    dplyr::mutate(specialty_shown = "not shown",
                  certificate_shown = "urogynecology",
                  certificate_source = board_page)
  testthat::expect_equal(
    unique(read_adjudication(shown, make_key(), board_pages,
                             "Sheet 1")$certificate_shown), "urogynecology"
  )
})

testthat::test_that("where reviewers differ, the match stays open", {
  first <- read_adjudication(make_judged(), make_key(), judge_pages, "Sheet 1")
  second <- dplyr::mutate(
    first, identity_outcome = c("incorrect", "incorrect", "ambiguous", NA),
    specialty_shown = "other"
  )
  both <- combine_reviewers(first, second)
  testthat::expect_equal(both$identity_outcome,
                         c("ambiguous", "incorrect", "ambiguous", NA))
  testthat::expect_equal(both$reviewers_differ, c(TRUE, FALSE, FALSE, FALSE))
  testthat::expect_equal(unique(both$specialty_shown), "reviewers differ")
  agreed <- combine_reviewers(first, first)
  testthat::expect_equal(agreed$identity_outcome, first$identity_outcome)
  testthat::expect_false(any(agreed$reviewers_differ))
})

testthat::test_that("the reviewers' sheets hide what the matching decided", {
  shown <- names(make_adjudicator_sheet(tibble::tibble(
    case = 1, candidate = "A", surgeon_names = "made up", same_person = NA,
    certificate_found = NA, source_used = NA, notes = NA
  )))
  hidden <- c("decision", "points", "link_change", "is_calibration",
              "is_changed", "old_group", "new_group", "same_person",
              "is_reserved", "needs_a_person")
  testthat::expect_length(intersect(shown, hidden), 0)
  testthat::expect_true(all(judgment_columns %in% shown))
})

# ---- the figures ----
testthat::test_that("the joined interval is right against a known answer", {
  # one part alone gives its own exact interval back
  alone <- join_parts(tibble::tibble(n_links = 100, n_judged = 50, n_right = 48))
  exact <- stats::binom.test(48, 50)$conf.int
  testthat::expect_equal(alone$low_pct, 100 * exact[1])
  testthat::expect_equal(alone$high_pct, 100 * exact[2])
  # two parts, by hand: 0.75 x 1 + 0.25 x 0.8 = 0.95
  joined <- join_parts(tibble::tibble(n_links = c(300, 100),
                                      n_judged = c(40, 20),
                                      n_right = c(40, 16)))
  low_1 <- stats::binom.test(40, 40)$conf.int[1]
  low_2 <- stats::binom.test(16, 20)$conf.int[1]
  testthat::expect_equal(joined$precision_pct, 95)
  testthat::expect_equal(
    joined$low_pct,
    100 * (0.95 - sqrt((0.75 * (1 - low_1))^2 + (0.25 * (0.8 - low_2))^2))
  )
  # no wrong link still leaves room for doubt
  testthat::expect_lt(joined$low_pct, 95)
  # Hall of Shame: a percentage from a handful of links
  few <- join_parts(tibble::tibble(n_links = c(300, 100), n_judged = c(40, 9),
                                   n_right = c(40, 9)))
  testthat::expect_true(is.na(few$precision_pct))
})

testthat::test_that("the joined interval holds the truth about 95% of the time", {
  set.seed(1)
  truth <- 0.7 * 0.97 + 0.3 * 0.85
  covered <- purrr::map_lgl(1:1500, function(i) {
    found <- join_parts(tibble::tibble(
      n_links = c(70, 30), n_judged = c(55, 30),
      n_right = stats::rbinom(2, c(55, 30), c(0.97, 0.85))
    ))
    found$low_pct <= 100 * truth && 100 * truth <= found$high_pct
  })
  testthat::expect_gt(mean(covered), 0.94)
})

make_link_cases <- function() {
  # 400 surgeons: 300 unchanged links, 100 changed ones, a third of these wrong
  tibble::tibble(
    npi = sprintf("n%03d", 1:400), board_id = sprintf("b%03d", 1:400),
    decision = "Matched", is_changed = 1:400 > 300,
    is_calibration = 1:400 %in% c(1:60, 301:320),
    is_checked = .data$is_calibration | .data$is_changed,
    identity_outcome = dplyr::case_when(
      !.data$is_checked ~ NA_character_, 1:400 <= 300 ~ "confirmed",
      1:400 %% 3 == 0 ~ "incorrect", TRUE ~ "confirmed"
    )
  )
}

testthat::test_that("changed links don't distort the precision", {
  link_cases <- make_link_cases()
  found <- estimate_precision(link_cases, "New matching")
  pick <- function(part, counted = "Settled links only") {
    dplyr::filter(found, .data$part == .env$part, .data$counted == .env$counted)
  }
  # Hall of Shame: all the checked links as if they were one random sample
  naive <- 100 * mean(link_cases$identity_outcome[link_cases$is_checked] ==
                        "confirmed")
  truth <- 100 * (300 + sum(301:400 %% 3 != 0)) / 400
  weighted <- pick(precision_parts[3])
  testthat::expect_equal(weighted$precision_pct, truth)
  testthat::expect_gt(abs(naive - truth), 5)
  testthat::expect_false(any(found$n_links_checked == sum(link_cases$is_checked)
                             & found$part != precision_parts[3]))
  testthat::expect_equal(pick(precision_parts[2])$n_links_checked, 100)
  testthat::expect_equal(pick(precision_parts[1])$n_links_checked, 80)
})

testthat::test_that("hard cases and unseen links are weighed as they should", {
  # half the changed links are set aside for the test, so nobody looked at them
  link_cases <- make_link_cases() |>
    dplyr::mutate(
      is_checked = .data$is_checked & !(.data$is_changed & 1:400 > 350),
      is_calibration = .data$is_calibration & .data$is_checked,
      identity_outcome = ifelse(.data$is_checked, .data$identity_outcome, NA)
    )
  weighted <- function(rows) {
    estimate_precision(rows, "New matching") |>
      dplyr::filter(.data$part == precision_parts[3],
                    .data$counted == "Settled links only")
  }
  n_right <- sum(301:350 %% 3 != 0)
  testthat::expect_equal(weighted(link_cases)$precision_pct,
                         100 * (0.75 + 0.25 * n_right / 50))
  # Hall of Shame: hard cases, picked because they're hard, read as random ones
  hard <- dplyr::mutate(link_cases, is_checked = .data$is_checked |
                          1:400 %in% 100:120, identity_outcome = ifelse(
                            1:400 %in% 100:120, "incorrect",
                            .data$identity_outcome
                          ))
  testthat::expect_equal(weighted(hard)$precision_pct,
                         weighted(link_cases)$precision_pct)
})

testthat::test_that("open answers are counted both ways and never as right", {
  link_cases <- make_link_cases() |>
    dplyr::mutate(identity_outcome = replace(
      .data$identity_outcome, 1:10, "insufficient evidence"
    ))
  random_rows <- estimate_precision(link_cases, "New matching") |>
    dplyr::filter(.data$part == precision_parts[1])
  n_wrong <- sum(301:320 %% 3 == 0)
  testthat::expect_equal(random_rows$n_links_judged, c(70, 80))
  testthat::expect_equal(random_rows$n_wrong, c(n_wrong, n_wrong + 10))
  testthat::expect_lt(random_rows$precision_pct[2], random_rows$precision_pct[1])
})

testthat::test_that("recall rests on confirmed matches in the random part", {
  case_rows <- tibble::tibble(
    is_calibration = c(rep(TRUE, 40), rep(FALSE, 20)),
    true_id = c(rep("b", 30), rep(NA, 10), rep("b", 20)),
    accepted_id = c(rep("b", 24), rep(NA, 3), rep("c", 3), rep(NA, 10),
                    rep("b", 20))
  )
  found <- estimate_recall(case_rows, "accepted_id", "New matching")
  testthat::expect_equal(found$n_confirmed, 30)
  # accepted for another person isn't found
  testthat::expect_equal(found$n_accepted, 24)
  testthat::expect_equal(found$recall_pct, 80)
  few <- estimate_recall(case_rows[1:5, ], "accepted_id", "New matching")
  testthat::expect_true(is.na(few$recall_pct))
})

testthat::test_that("a case is settled only by a yes or by a no for everyone", {
  pairs <- tibble::tibble(
    npi = c("n1", "n1", "n2", "n2", "n3", "n3", "n4", "n5"),
    board_id = c("a", "b", "c", "d", "e", "f", NA, "g"),
    identity_outcome = c("confirmed", "incorrect", "incorrect", "incorrect",
                         "incorrect", "insufficient evidence", NA, "ambiguous"),
    reviewers_differ = c(rep(FALSE, 7), TRUE)
  )
  found <- summarise_cases(pairs)
  testthat::expect_equal(found$case_outcome, c(
    "confirmed", "incorrect", "insufficient evidence", "no listed person",
    "ambiguous"
  ))
  testthat::expect_equal(found$is_settled, c(TRUE, TRUE, FALSE, FALSE, FALSE))
  testthat::expect_equal(found$true_id, c("a", NA, NA, NA, NA))
})

testthat::test_that("we can see whose evidence is missing", {
  # Hall of Shame: big employers' sites bar the look-ups, so their surgeons
  # have no evidence and the figures speak only for the others
  case_rows <- tibble::tibble(
    case = 1:40, is_calibration = 1:40 <= 25, is_changed = 1:40 > 20,
    accepted_id = ifelse(1:40 <= 30, "b", NA),
    new_group = rep(group_names, each = 20)
  )
  lookups <- tibble::tibble(case = 1:40, result = ifelse(
    1:40 %in% 1:10, "nothing usable", "page saved"
  ))
  found <- compare_evidence(case_rows, lookups)
  pick <- function(name) dplyr::filter(found, .data$cases == name)
  testthat::expect_equal(pick("Every case")$n_page_saved, 30)
  testthat::expect_equal(pick("Accepted by the rule")$pct_page_saved, 100 * 2 / 3)
  testthat::expect_equal(pick("Left open by the rule")$pct_page_saved, 100)
  testthat::expect_equal(pick(group_names[1])$n_cases, 20)
  testthat::expect_true(is.na(
    compare_evidence(case_rows[1:5, ], lookups)$pct_page_saved[1]
  ))
})

testthat::test_that("the whole stage runs from the look-ups to the ledger", {
  work_folder <- withr::local_tempdir()
  stage <- file.path(work_folder, "calibration")
  n <- 60
  npis <- sprintf("1%09d", seq_len(n))
  matched <- list(
    board_list = tibble::tibble(
      board_id = paste0("b", seq_len(n)), board_name = "Made Up",
      old_npi = ifelse(seq_len(n) <= 50, npis, NA)
    ),
    decisions = tibble::tibble(
      npi = npis, board_id = ifelse(seq_len(n) <= 55, paste0("b", 1:n), NA),
      decision = ifelse(seq_len(n) <= 55, "Matched", "For review"),
      reason = NA_character_
    )
  )
  cases <- dplyr::mutate(
    matched$decisions, is_calibration = seq_len(n) <= 40,
    is_changed = seq_len(n) > 50, is_checked = TRUE, is_reserved = FALSE,
    link_change = "made up", old_group = group_names[2],
    new_group = group_names[1]
  )
  key <- tibble::tibble(case = seq_len(n), candidate = "A", npi = npis,
                        board_id = paste0("b", seq_len(n)))
  blank <- dplyr::transmute(
    key, .data$case, .data$candidate, surgeon_npi = .data$npi,
    surgeon_names = "Made Up", listed_name = "Made Up", same_person = NA,
    certificate_found = NA, source_used = NA, notes = NA
  )
  save_it <- function(rows, file_name) {
    write_private(rows, file_name, stage, verbose = FALSE)
  }
  purrr::iwalk(
    list(cases.csv = cases, answer_key.csv = key, reviewer_1.csv = blank,
         reviewer_2.csv = blank[n:1, ], lookups.csv = make_lookups(n),
         evidence.csv = make_pages(n), sites_checked.csv = make_sites()),
    save_it
  )
  matched_file <- list(matched = matched)
  start_adjudication(stage, verbose = FALSE)
  testthat::expect_error(start_adjudication(stage, verbose = FALSE),
                         "Already there")
  testthat::expect_error(
    account_for_cases(matched_file, stage, work_folder, verbose = FALSE),
    "not one of"
  )
  fill_in <- function(file_name) {
    read_sheet(stage, file_name) |>
      dplyr::mutate(
        identity_outcome = dplyr::case_when(
          .data$case == 1 ~ "insufficient evidence",
          .data$case == 2 ~ "incorrect", TRUE ~ "confirmed"
        ),
        identity_source = page, specialty_shown = "not shown",
        certificate_shown = ifelse(.data$case == 3, "general only",
                                   "not shown"),
        certificate_source = page, explanation = "made up"
      ) |>
      dplyr::mutate(identity_source = ifelse(.data$case == 1, NA,
                                             .data$identity_source)) |>
      save_it(file_name)
  }
  purrr::walk(adjudicator_files, fill_in)
  tables <- account_for_cases(matched_file, stage, work_folder, verbose = FALSE)
  ledger <- readr::read_csv(file.path(stage, "adjudication_ledger.csv"),
                            show_col_types = FALSE)
  testthat::expect_setequal(ledger$case, seq_len(n))
  testthat::expect_true(all(c(
    "first_outcome", "second_outcome", "identity_outcome", "source_addresses",
    "read_on", "lookup_reason", "rule_decision", "specialty_shown",
    "certificate_shown"
  ) %in% names(ledger)))
  testthat::expect_equal(ledger$lookup_reason[ledger$case == 1],
                         "the site refused")
  testthat::expect_equal(tables$coverage$n_cases[1], n)
  testthat::expect_equal(tables$coverage$n_settled[1], n - 1)
  count_of <- function(kind) {
    tables$discrepancies$n_cases[tables$discrepancies$discrepancy == kind]
  }
  testthat::expect_equal(count_of(discrepancy_kinds[["accepted_wrong"]]), 1)
  testthat::expect_equal(count_of(discrepancy_kinds[["missed"]]), 5)
  testthat::expect_equal(count_of(discrepancy_kinds[["old_wrong"]]), 1)
  testthat::expect_equal(count_of(discrepancy_kinds[["only_general"]]), 1)
  # nothing that leaves the computer holds a number or a name
  shared <- list.files(work_folder, "csv$", full.names = TRUE) |>
    purrr::map_chr(readr::read_file) |>
    paste(collapse = " ")
  testthat::expect_false(any(stringr::str_detect(shared, npis)))
  testthat::expect_false(grepl("Made Up|hospital", shared))
  testthat::expect_equal(tables$evidence_by_group$n_page_saved[1], n - 1)
  testthat::expect_gte(length(list.files(work_folder, "csv$")), 6)
})
