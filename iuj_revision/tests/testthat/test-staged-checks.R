# Calibration first, then a frozen rule, then a sealed test. All made up.
# The made-up files come from the test of the run, without its tests
parse(testthat::test_path("test-npi-matching-run.R")) |>
  purrr::discard(function(line) {
    startsWith(paste(deparse(line), collapse = " "), "testthat::test_that")
  }) |>
  purrr::walk(eval, envir = globalenv())

make_split_input <- function(n = 900) {
  tibble::tibble(
    npi = sprintf("%04d", 1:n),
    decision = rep(c("Matched", "Matched", "For review"), length.out = n),
    link_change = ifelse(1:n %% 10 == 0, "New link", "Same person as before"),
    group_changes = 1:n == 7, needs_a_person = 1:n == 8
  )
}

testthat::test_that("the test's surgeons are set aside before any look-up", {
  split <- split_surgeons(make_split_input())
  testthat::expect_equal(sum(split$is_reserved), 540)
  calibration <- draw_calibration_cases(split, 100)
  testthat::expect_equal(sum(calibration$is_calibration), 100)
  # Hall of Shame: every changed link used to be looked up before the test
  testthat::expect_false(any(calibration$is_checked & calibration$is_reserved))
  test_cases <- draw_test_cases(split, 360)
  testthat::expect_equal(sum(test_cases$is_validation),
                         min(360, sum(split$is_reserved &
                                        split$decision == "Matched")))
  testthat::expect_true(all(
    test_cases$decision[test_cases$is_validation] == "Matched"
  ))
  testthat::expect_false(any(test_cases$is_checked & calibration$is_checked))
  testthat::expect_true(all(
    draw_test_cases(split, 100)$is_validation <= split$is_reserved
  ))
  # between them, every changed link and every case for a person is looked up
  testthat::expect_true(all(
    (test_cases$is_checked | calibration$is_checked)[
      split$is_changed | split$needs_a_person
    ]
  ))
  # changed links are in the test as often as elsewhere, not left out
  testthat::expect_gt(mean(split$is_changed[test_cases$is_validation]), 0.05)
})

testthat::test_that("the split is the same whatever the order of the rows", {
  comparison <- make_split_input()
  testthat::expect_equal(split_surgeons(comparison[rev(1:900), ]),
                         split_surgeons(comparison))
})

testthat::test_that("the test sample stays random when links are wrong", {
  # 5 in 100 changed links wrong. The test must find the true rate on average
  comparison <- make_split_input() |>
    dplyr::mutate(is_wrong = .data$link_change == "New link" &
                    seq_len(900) %% 20 == 0)
  accepted <- comparison$decision == "Matched"
  true_rate <- mean(comparison$is_wrong[accepted])
  found <- purrr::map_dbl(1:200, function(seed) {
    drawn <- draw_test_cases(split_surgeons(comparison, seed = seed), 150, seed)
    mean(drawn$is_wrong[drawn$is_validation])
  })
  testthat::expect_lt(abs(mean(found) - true_rate), 0.004)
})

# ---- evidence ----
make_evidence <- function(address = "https://www.hospital.example/doctor") {
  tibble::tibble(case = 1L, source_address = address, read_on = "2026-12-28",
                 what_it_says = "Training, city and full name")
}
make_answer <- function(source_used, same_person = "yes") {
  tibble::tibble(case = 1L, candidate = "A", same_person, source_used)
}

testthat::test_that("evidence needs an address, a date and what it says", {
  testthat::expect_equal(check_evidence(make_evidence())$host,
                         "www.hospital.example")
  testthat::expect_error(check_evidence(make_evidence("the hospital's page")),
                         "full web address")
  testthat::expect_error(
    check_evidence(dplyr::mutate(make_evidence(), read_on = "yesterday")),
    "without its date"
  )
  testthat::expect_error(
    check_evidence(dplyr::mutate(make_evidence(), what_it_says = NA)),
    "what the page shows"
  )
  testthat::expect_error(
    check_evidence(make_evidence("https://www.certificationmatters.org/x")),
    "stay away"
  )
})

testthat::test_that("the match's own sources can't prove the match", {
  registry <- "https://npiregistry.cms.hhs.gov/a"
  hospital <- "https://www.hospital.example/doctor"
  evidence <- check_evidence(dplyr::bind_rows(make_evidence(registry),
                                              make_evidence(hospital)))
  testthat::expect_error(
    check_sources(make_answer(registry), evidence, "Sheet 1"), "alone"
  )
  both_used <- make_answer(paste(registry, hospital, sep = "; "))
  testthat::expect_equal(check_sources(both_used, evidence, "Sheet 1"),
                         both_used)
  testthat::expect_error(
    check_sources(make_answer("https://other.example"), evidence, "Sheet 1"),
    "isn't in evidence.csv"
  )
  # "unclear" needs no proof
  unclear <- make_answer("none found", "unclear")
  testthat::expect_equal(check_sources(unclear, evidence, "Sheet 1"), unclear)
  # a look-alike address isn't the registry
  testthat::expect_false(is_from("notcms.gov", sources_behind_match))
})

# ---- a person ----
make_both <- function(first, second, certificate = "general only") {
  sheet <- function(answers) {
    tibble::tibble(case = seq_along(answers), candidate = "A",
                   npi = as.character(case), board_id = "b",
                   same_person = answers, certificate_found = certificate)
  }
  join_reviewers(sheet(first), sheet(second))
}

testthat::test_that("differences and unclear answers all go to a person", {
  both <- make_both(c("yes", "no", "unclear", "yes"),
                    c("yes", "yes", "unclear", "yes"))
  testthat::expect_equal(both$needs_person, c(FALSE, TRUE, TRUE, FALSE))
  testthat::expect_true(all(
    make_both("yes", "yes", "unclear")$needs_person
  ))
  picked <- pick_person_cases(both, 1)
  testthat::expect_length(picked$quality, 1)
  testthat::expect_setequal(setdiff(picked$all, picked$quality), c(2, 3))
})

testthat::test_that("the cases for a person stay the same on every reading", {
  both <- make_both(rep("yes", 200), rep("yes", 200))
  picked <- pick_person_cases(both, 50)
  testthat::expect_length(picked$all, 50)
  testthat::expect_equal(pick_person_cases(both, 50), picked)
})

testthat::test_that("a person can overturn two reviewers who agree", {
  both <- make_both(rep("yes", 3), rep("yes", 3))
  person <- tibble::tibble(case = 1:2, candidate = "A",
                           same_person = c("yes", "no"),
                           certificate_found = "general only")
  settled <- use_person_answers(both, person)
  testthat::expect_equal(settled$same_person, c("yes", "no", "yes"))
  testthat::expect_equal(check_quality(settled, 1:2)$n_overturned, 1)
})

# ---- from the first draw to the verdict ----
fill_stage <- function(fake, stage_name, file_name, unclear_case = 0,
                       wrong_npi = "none") {
  stage_path <- function(name) private_in(fake, stage_name, name)
  sheet <- readr::read_csv(stage_path(file_name), show_col_types = FALSE)
  readr::write_csv(
    dplyr::distinct(sheet, .data$case) |>
      dplyr::mutate(source_address = paste0("https://hospital.example/",
                                            .data$case),
                    read_on = "2026-12-28", what_it_says = "Name and training"),
    stage_path("evidence.csv"),
    append = !stringr::str_detect(file_name, "reviewer_1")
  )
  dplyr::mutate(
    sheet,
    same_person = dplyr::case_when(
      .data$case == unclear_case ~ "unclear",
      .data$surgeon_npi == wrong_npi ~ "no",
      .data$listed_obgyn_board_year == 2008 ~ "yes", TRUE ~ "no"
    ),
    certificate_found = ifelse(.data$surgeon_npi <= 1e9 + 1040,
                               "urogynecology", "general only"),
    source_used = paste0("https://hospital.example/", .data$case)
  ) |>
    readr::write_csv(stage_path(file_name), na = "")
}
finish_stage <- function(fake, stage_name, step, ...) {
  fill_stage(fake, stage_name, "reviewer_1.csv", ...)
  fill_stage(fake, stage_name, "reviewer_2.csv", unclear_case = 1, ...)
  testthat::expect_error(run_fake(fake, step), "A person looks up")
  fill_stage(fake, stage_name, "person_answers.csv", ...)
  run_fake(fake, step)
}

testthat::test_that("the test stays sealed until the rule is frozen", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_matching_inputs()
  testthat::expect_error(run_fake(fake, "calibrate"), "Run full first")
  run_fake(fake, "full")
  testthat::expect_error(run_fake(fake, "test"), "Freeze the rule first")
  testthat::expect_error(run_fake(fake, "freeze"), "Run learn first")
  run_fake(fake, "calibrate")
  testthat::expect_error(run_fake(fake, "calibrate"), "Already there")
  split <- readr::read_csv(private_in(fake, "split.csv"), col_types = "cl")
  looked_up <- readr::read_csv(private_in(fake, "calibration",
                                          "answer_key.csv"),
                               col_types = readr::cols(npi = "c"))$npi
  testthat::expect_false(any(looked_up %in% split$npi[split$is_reserved]))

  learned <- finish_stage(fake, "calibration", "learn")
  testthat::expect_true("verified_clues" %in% names(learned))
  testthat::expect_lt(learned$agreement$pct_agreement, 100)
  testthat::expect_error(run_fake(fake, "judge"), "Freeze the rule first")
  run_fake(fake, "freeze")
  testthat::expect_error(run_fake(fake, "freeze"), "already frozen")
  run_fake(fake, "test")
  tested <- readr::read_csv(private_in(fake, "test", "answer_key.csv"),
                            col_types = readr::cols(npi = "c"))$npi
  testthat::expect_true(all(tested %in% split$npi[split$is_reserved]))
  testthat::expect_length(intersect(tested, looked_up), 0)

  judged <- finish_stage(fake, "test", "judge")
  testthat::expect_equal(judged$precision$n_wrong[1], 0)
  # nobody wrong, but far too few links to pass
  testthat::expect_false(judged$standard$meets_standard)
  testthat::expect_equal(judged$acceptance$n_surgeons, 60)
  testthat::expect_equal(
    judged$acceptance$n_accepted + judged$acceptance$n_open, 60
  )
  testthat::expect_setequal(
    list.dirs(tables_in(fake), full.names = FALSE, recursive = FALSE),
    c("calibration", "test", "accuracy", "after_review")
  )
  # nothing with a name or a number leaves
  all_text <- unlist(purrr::map(
    list.files(tables_in(fake), "csv$", full.names = TRUE, recursive = TRUE),
    readLines
  ))
  testthat::expect_false(any(stringr::str_detect(
    all_text, "\\b1\\d{9}\\b|LAST[A-Z]|FIRST[A-Z]"
  )))
})

testthat::test_that("two reviewers who are both wrong are caught by a person", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_matching_inputs()
  run_fake(fake, "full")
  run_fake(fake, "calibrate")
  first_npi <- readr::read_csv(private_in(fake, "calibration",
                                          "answer_key.csv"),
                               show_col_types = FALSE)$npi[1]
  fill_stage(fake, "calibration", "reviewer_1.csv", wrong_npi = first_npi)
  fill_stage(fake, "calibration", "reviewer_2.csv", wrong_npi = first_npi)
  testthat::expect_error(run_fake(fake, "learn"), "A person looks up")
  fill_stage(fake, "calibration", "person_answers.csv")
  learned <- run_fake(fake, "learn")
  testthat::expect_equal(learned$agreement$n_overturned, 1)
})

testthat::test_that("one overturned case sends all the others to a person", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_matching_inputs()
  run_fake(fake, "full")
  run_fake(fake, "calibrate")
  read_once <- function() {
    settle_stage(private_in(fake, "calibration"), n_quality = 3,
                 verbose = FALSE)
  }
  # the reviewers miss everyone's certificate, and agree on it
  fill_wrong <- function(file_name) {
    fill_stage(fake, "calibration", file_name) |>
      dplyr::mutate(certificate_found = "none") |>
      readr::write_csv(private_in(fake, "calibration", file_name), na = "")
  }
  fill_wrong("reviewer_1.csv")
  fill_wrong("reviewer_2.csv")
  testthat::expect_error(read_once(), "looks up 3 cases")
  fill_stage(fake, "calibration", "person_answers.csv")
  testthat::expect_error(read_once(), "person_answers_rest.csv")
  fill_stage(fake, "calibration", "person_answers_rest.csv")
  answers <- read_once()
  testthat::expect_equal(answers$agreement$n_overturned, 3)
  testthat::expect_false("none" %in% answers$settled$certificate_found)
})

testthat::test_that("a run of package dec28t can still be checked", {
  # Hall of Shame: its list of frozen files left out every file in R/
  private_folder <- tempfile("private_")
  dir.create(private_folder)
  package_folder <- testthat::test_path("..", "..")
  packages <- readr::read_csv(
    file.path(package_folder, "inputs", "earlier_packages.csv"),
    show_col_types = FALSE
  )
  save_frozen <- function(plan_hash) {
    readr::write_csv(tibble::tibble(file_name = "NPI_MATCHING_PLAN.md",
                                    sha256 = plan_hash),
                     file.path(private_folder, "frozen_files.csv"))
  }
  save_frozen(packages$plan_sha256[1])
  testthat::expect_equal(find_run_rule(private_folder, package_folder),
                         packages$rule_sha256[1])
  save_frozen("another plan")
  testthat::expect_error(find_run_rule(private_folder, package_folder),
                         "wasn't recorded")
})

testthat::test_that("a changed rule keeps the first run and the same split", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  fake <- write_matching_inputs()
  # a copy of the package, so its rule can change
  copy_folder <- tempfile("package_")
  dir.create(file.path(copy_folder, "inputs"), recursive = TRUE)
  package_folder <- testthat::test_path("..", "..")
  file.copy(file.path(package_folder, c("R", "NPI_MATCHING_PLAN.md")),
            copy_folder, recursive = TRUE)
  file.copy(short_names_path, file.path(copy_folder, "inputs"))
  run_copy <- function(step) {
    run_npi_matching(
      input_paths = fake$paths, roster_path = fake$roster,
      nppes_path = fake$nppes, step = step, known_totals = fake$totals,
      known_rise = 0,
      short_names = file.path(copy_folder, "inputs", "common_short_names.csv"),
      verbose = FALSE
    )
  }
  change_rule <- function() {
    cat("\n# changed\n", file = file.path(copy_folder, "R", rule_file),
        append = TRUE)
  }
  run_copy("full")
  run_copy("calibrate")
  change_rule()
  testthat::expect_error(run_copy("full"), "only after the calibration")
  fill_stage(fake, "calibration", "reviewer_1.csv")
  fill_stage(fake, "calibration", "reviewer_2.csv")
  testthat::expect_error(run_copy("learn"), "A person looks up")
  fill_stage(fake, "calibration", "person_answers.csv")
  run_copy("learn")
  testthat::expect_error(run_copy("freeze"), "Run full again first")
  split_before <- readLines(private_in(fake, "split.csv"))
  run_copy("full")
  testthat::expect_length(
    list.files(private_in(fake), "^run_[0-9a-f]{8}$"), 1
  )
  testthat::expect_equal(readLines(private_in(fake, "split.csv")),
                         split_before)
  run_copy("freeze")
  # a frozen rule doesn't cover a matching made with another one
  frozen_path <- private_in(fake, "frozen_files.csv")
  frozen <- readr::read_csv(frozen_path, col_types = readr::cols(.default =
                                                                   "c"))
  dplyr::mutate(frozen, sha256 = ifelse(.data$file_name == rule_file, "0",
                                        .data$sha256)) |>
    readr::write_csv(frozen_path)
  testthat::expect_error(run_copy("test"), "needs a new test")
  readr::write_csv(frozen, frozen_path)
  change_rule()
  testthat::expect_error(run_copy("test"), "needs a new test")
  testthat::expect_error(run_copy("full"), "The rule is frozen")
})
