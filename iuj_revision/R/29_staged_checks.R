# The checking after the matching, in the order the plan fixes: calibration,
# a frozen rule, then a sealed test on surgeons that nobody has looked up.
# Every file with names or provider numbers stays on this computer.

min_settled <- 300
rule_file <- "27_npi_matching.R"
# places the match itself was made from. They can't prove who someone is
sources_behind_match <- c("cms.hhs.gov", "cms.gov", "medicare.gov", "abog.org",
                          "npidb.org", "npino.com", "npi.io")
# sites that ask programs to stay away
refused_sources <- c("certificationmatters.org")

# ---- Who is looked up, and when ----

#' @noRd
split_surgeons <- function(comparison, reserved_share = 0.6, seed = 57288) {
  # before anyone is looked up, so the test holds changed links too
  ordered <- dplyr::arrange(comparison, .data$npi)
  set.seed(seed)
  reserved_ids <- sample(ordered$npi, round(reserved_share * nrow(ordered)))
  dplyr::mutate(
    ordered, is_reserved = .data$npi %in% reserved_ids,
    is_changed = .data$group_changes |
      !.data$link_change %in% c("Same person as before",
                                "No link before or now")
  )
}

#' @noRd
draw_calibration_cases <- function(split, n_calibration = 100, seed = 57288) {
  free_ids <- split$npi[!split$is_reserved]
  set.seed(seed + 2)
  drawn_ids <- free_ids[sample.int(length(free_ids),
                                   min(n_calibration, length(free_ids)))]
  dplyr::mutate(
    split, is_calibration = .data$npi %in% drawn_ids, is_validation = FALSE,
    is_checked = !.data$is_reserved &
      (.data$is_calibration | .data$is_changed | .data$needs_a_person)
  )
}

#' @noRd
draw_test_cases <- function(split, n_test = 360, seed = 57288) {
  accepted_ids <- split$npi[split$is_reserved & split$decision == "Matched"]
  set.seed(seed + 3)
  drawn_ids <- accepted_ids[sample.int(length(accepted_ids),
                                       min(n_test, length(accepted_ids)))]
  dplyr::mutate(
    split, is_calibration = FALSE, is_validation = .data$npi %in% drawn_ids,
    is_checked = .data$is_reserved &
      (.data$is_validation | .data$is_changed | .data$needs_a_person)
  )
}

# ---- Evidence ----

#' @noRd
find_host <- function(address) {
  stringr::str_extract(stringr::str_to_lower(address),
                       "(?<=^https?://)[^/:?#]+")
}

#' @noRd
is_from <- function(host, sites) {
  purrr::map_lgl(host, function(one_host) {
    any(one_host == sites | endsWith(one_host, paste0(".", sites)))
  })
}

#' @noRd
check_evidence <- function(evidence) {
  stop_on_columns(names(evidence), c("case", "source_address", "read_on",
                                     "what_it_says"), "evidence.csv")
  found <- dplyr::mutate(evidence, host = find_host(.data$source_address))
  assertthat::assert_that(
    !anyNA(found$host),
    msg = "Stop. evidence.csv has a row without a full web address"
  )
  assertthat::assert_that(
    all(stringr::str_detect(found$read_on, "^\\d{4}-\\d{2}-\\d{2}$") %in% TRUE),
    msg = "Stop. evidence.csv has a row without its date, as 2026-12-28"
  )
  assertthat::assert_that(
    all(stringr::str_detect(found$what_it_says, "\\S") %in% TRUE),
    msg = "Stop. evidence.csv has a row that doesn't say what the page shows"
  )
  assertthat::assert_that(
    !any(is_from(found$host, refused_sources)),
    msg = "Stop. evidence.csv uses a site that asks programs to stay away"
  )
  found
}

#' @noRd
check_sources <- function(answers, evidence, sheet_name) {
  # a yes or a no must rest on saved evidence, and not on the match's own files
  decided <- answers |>
    dplyr::summarise(is_decided = any(.data$same_person %in% c("yes", "no")),
                     source_used = dplyr::first(.data$source_used),
                     .by = "case") |>
    dplyr::filter(.data$is_decided) |>
    dplyr::mutate(source_address = stringr::str_split(.data$source_used,
                                                      "[;\\s]+")) |>
    tidyr::unnest("source_address") |>
    dplyr::filter(nzchar(.data$source_address))
  saved <- evidence |>
    dplyr::transmute(.data$case, .data$host,
                     source_address = stringr::str_to_lower(
                       .data$source_address
                     )) |>
    dplyr::distinct()
  unsaved <- dplyr::anti_join(decided, saved, by = c("case", "source_address"))
  assertthat::assert_that(
    nrow(unsaved) == 0,
    msg = paste("Stop.", sheet_name, "names a source that isn't in",
                "evidence.csv, first in case", unsaved$case[1])
  )
  proof <- decided |>
    dplyr::inner_join(saved, by = c("case", "source_address"),
                      relationship = "many-to-one") |>
    dplyr::summarise(is_enough = any(!is_from(.data$host,
                                              sources_behind_match)),
                     .by = "case")
  assertthat::assert_that(
    all(proof$is_enough),
    msg = paste("Stop.", sheet_name, "decides on the match's own sources",
                "alone, first in case", proof$case[!proof$is_enough][1])
  )
  answers
}

# ---- Two reviewers, then a person ----

#' @noRd
join_reviewers <- function(first_answers, second_answers) {
  both <- first_answers |>
    dplyr::rename(first_person = "same_person",
                  first_certificate = "certificate_found") |>
    dplyr::left_join(
      dplyr::select(second_answers, "case", "candidate",
                    second_person = "same_person",
                    second_certificate = "certificate_found"),
      by = c("case", "candidate"), relationship = "one-to-one"
    )
  same_answer <- function(first, second) {
    (first == second & first != "unclear") %in% TRUE
  }
  dplyr::mutate(
    both,
    needs_person = !all(
      (is.na(.data$board_id) |
         same_answer(.data$first_person, .data$second_person)) &
        same_answer(.data$first_certificate, .data$second_certificate)
    ), .by = "case"
  )
}

#' @noRd
pick_person_cases <- function(both, n_quality = 50, seed = 57288) {
  # agreed cases are mixed in, and the sheet doesn't say which they are
  unsettled <- unique(both$case[both$needs_person])
  agreed <- setdiff(unique(both$case), unsettled)
  set.seed(seed + 4)
  quality <- agreed[sample.int(length(agreed), min(n_quality, length(agreed)))]
  person_cases <- c(unsettled, quality)
  list(quality = quality,
       all = person_cases[sample.int(length(person_cases))])
}

#' @noRd
use_person_answers <- function(both, person_answers) {
  # the person's word stands wherever they looked
  both |>
    dplyr::left_join(
      dplyr::transmute(person_answers, .data$case, .data$candidate,
                       person_person = .data$same_person,
                       person_certificate = .data$certificate_found,
                       person_looked = TRUE),
      by = c("case", "candidate"), relationship = "one-to-one"
    ) |>
    dplyr::mutate(
      person_looked = .data$person_looked %in% TRUE,
      same_person = ifelse(.data$person_looked, .data$person_person,
                           .data$first_person),
      certificate_found = ifelse(.data$person_looked,
                                 .data$person_certificate,
                                 .data$first_certificate),
      was_overturned = .data$person_looked & !.data$needs_person &
        !((is.na(.data$board_id) |
             .data$same_person == .data$first_person) &
            .data$certificate_found == .data$first_certificate)
    )
}

#' @noRd
check_quality <- function(settled, quality_cases) {
  checked <- settled |>
    dplyr::filter(.data$case %in% quality_cases) |>
    dplyr::summarise(is_wrong = any(.data$was_overturned), .by = "case")
  tibble::tibble(n_agreed_checked = nrow(checked),
                 n_overturned = sum(checked$is_wrong))
}

# ---- Reading and writing one stage's sheets ----

#' @noRd
write_stage_sheets <- function(matched, cases, stage_folder, verbose = TRUE) {
  assertthat::assert_that(
    !dir.exists(stage_folder),
    msg = paste("Stop. Already there, and the sheets may be filled in:",
                stage_folder)
  )
  assertthat::assert_that(any(cases$is_checked),
                          msg = "Stop. There is nobody to look up")
  sheets <- make_check_sheets(matched, cases, verbose = verbose)
  sheets$evidence <- tibble::tibble(
    case = integer(), source_address = character(), read_on = character(),
    what_it_says = character()
  )
  sheets$cases <- cases
  purrr::iwalk(sheets, function(sheet, sheet_name) {
    write_private(sheet, paste0(sheet_name, ".csv"), stage_folder, FALSE,
                  verbose)
  })
  tibble::tibble(
    looked_up = c("Drawn at random", "Changed links or groups", "Everyone"),
    n_cases = mask_one_way(c(
      sum(cases$is_calibration | cases$is_validation),
      sum(cases$is_checked & cases$is_changed), sum(cases$is_checked)
    ))
  )
}

#' @noRd
write_person_sheet <- function(stage_folder, case_order, file_name,
                               verbose = TRUE) {
  read_sheet(stage_folder, "reviewer_1.csv") |>
    dplyr::filter(.data$case %in% case_order) |>
    dplyr::mutate(same_person = NA_character_, certificate_found =
                    NA_character_, source_used = NA_character_,
                  notes = NA_character_) |>
    dplyr::arrange(match(.data$case, case_order), .data$candidate) |>
    write_private(file_name, stage_folder, FALSE, verbose)
}

#' @noRd
settle_stage <- function(stage_folder, n_quality = 50, verbose = TRUE) {
  assertthat::assert_that(
    dir.exists(stage_folder),
    msg = paste("Stop. The sheets have not been made:", stage_folder)
  )
  answer_key <- read_sheet(stage_folder, "answer_key.csv")
  evidence <- check_evidence(read_sheet(stage_folder, "evidence.csv"))
  read_one <- function(file_name, wanted_cases = answer_key$case) {
    read_answers(read_sheet(stage_folder, file_name),
                 dplyr::filter(answer_key, .data$case %in% wanted_cases),
                 file_name) |>
      check_sources(evidence, file_name)
  }
  both <- join_reviewers(read_one("reviewer_1.csv"), read_one("reviewer_2.csv"))
  person_cases <- pick_person_cases(both, n_quality)
  ask_person <- function(case_order, file_name) {
    if (file.exists(file.path(stage_folder, file_name))) return(invisible())
    write_person_sheet(stage_folder, case_order, file_name, verbose)
    stop("A person looks up ", length(case_order), " cases in ", file_name,
         call. = FALSE)
  }
  ask_person(person_cases$all, "person_answers.csv")
  person_answers <- read_one("person_answers.csv", person_cases$all)
  settled <- use_person_answers(both, person_answers)
  quality <- check_quality(settled, person_cases$quality)
  rest_cases <- setdiff(unique(both$case), person_cases$all)
  if (quality$n_overturned > 0 && length(rest_cases) > 0) {
    ask_person(rest_cases, "person_answers_rest.csv")
    settled <- use_person_answers(both, dplyr::bind_rows(
      person_answers, read_one("person_answers_rest.csv", rest_cases)
    ))
  }
  asked <- dplyr::filter(settled, !is.na(.data$board_id))
  list(
    settled = settled,
    agreement = dplyr::mutate(
      quality, n_cases = dplyr::n_distinct(settled$case),
      pct_agreement = 100 * mean(asked$first_person == asked$second_person),
      kappa = calculate_kappa(asked$first_person, asked$second_person)
    )
  )
}

# ---- The frozen rule ----

#' @noRd
find_run_rule <- function(private_folder, code_folder) {
  # the rule file's checksum when the saved matching was made
  frozen <- readr::read_csv(file.path(private_folder, "frozen_files.csv"),
                            col_types = readr::cols(.default = "c"))
  run_hash <- frozen$sha256[frozen$file_name == rule_file]
  if (length(run_hash) == 0) {
    # package dec28t recorded its plan but not its R files
    packages <- readr::read_csv(
      file.path(code_folder, "inputs", "earlier_packages.csv"),
      col_types = readr::cols(.default = "c")
    )
    plan_hash <- frozen$sha256[frozen$file_name == "NPI_MATCHING_PLAN.md"]
    run_hash <- packages$rule_sha256[packages$plan_sha256 %in% plan_hash]
  }
  assertthat::assert_that(length(run_hash) == 1,
                          msg = "Stop. The matching's rule wasn't recorded")
  run_hash
}

#' @noRd
freeze_rule <- function(private_folder, code_folder, verbose = TRUE) {
  rule_path <- file.path(private_folder, "frozen_rule.csv")
  assertthat::assert_that(!file.exists(rule_path),
                          msg = "Stop. The rule is already frozen")
  assertthat::assert_that(
    file.exists(file.path(private_folder, "calibration", "settled.csv")),
    msg = "Stop. Run learn first. The calibration isn't finished"
  )
  rule_hash <- hash_file(file.path(code_folder, "R", rule_file))
  assertthat::assert_that(
    rule_hash == find_run_rule(private_folder, code_folder),
    msg = "Stop. The rule changed after the matching. Run full again first"
  )
  frozen_rule <- tibble::tibble(
    item = c(names(match_points), names(match_rule), "sha256", "frozen_at"),
    value = c(as.character(c(match_points, match_rule)), rule_hash,
              format(Sys.time(), "%Y-%m-%d %H:%M:%S UTC", tz = "UTC"))
  )
  write_private(frozen_rule, "frozen_rule.csv", private_folder, FALSE, verbose)
  frozen_rule
}

#' @noRd
stop_unless_frozen <- function(private_folder, code_folder) {
  rule_path <- file.path(private_folder, "frozen_rule.csv")
  assertthat::assert_that(
    file.exists(rule_path),
    msg = "Stop. Freeze the rule first. The test is sealed until then"
  )
  frozen_rule <- readr::read_csv(rule_path,
                                 col_types = readr::cols(.default = "c"))
  frozen_hash <- frozen_rule$value[frozen_rule$item == "sha256"]
  assertthat::assert_that(
    frozen_hash == hash_file(file.path(code_folder, "R", rule_file)),
    frozen_hash == find_run_rule(private_folder, code_folder),
    msg = "Stop. The rule isn't the frozen one. A new rule needs a new test"
  )
}

#' @noRd
keep_earlier_run <- function(private_folder, tables_folder, code_folder,
                             verbose = TRUE) {
  # a matching with changed points may replace the first one only in between
  # the calibration and the freeze. The first one is moved, never deleted
  if (!file.exists(file.path(private_folder, "matched.rds"))) return(FALSE)
  run_hash <- find_run_rule(private_folder, code_folder)
  assertthat::assert_that(
    run_hash != hash_file(file.path(code_folder, "R", rule_file)),
    msg = paste("Stop. Already there, with this same rule:", private_folder)
  )
  assertthat::assert_that(
    file.exists(file.path(private_folder, "calibration", "settled.csv")),
    msg = "Stop. Already there. The rule changes only after the calibration"
  )
  assertthat::assert_that(
    !file.exists(file.path(private_folder, "frozen_rule.csv")),
    msg = "Stop. The rule is frozen. A changed rule needs new surgeons"
  )
  move_files <- function(from_folder) {
    kept_folder <- file.path(from_folder,
                             paste0("run_", substr(run_hash, 1, 8)))
    dir.create(kept_folder)
    old_files <- list.files(from_folder, "\\.(csv|rds)$")
    # the split stays, so the same surgeons are kept for the test
    old_files <- setdiff(old_files, "split.csv")
    file.rename(file.path(from_folder, old_files),
                file.path(kept_folder, old_files))
    log_step("The first run is kept in ", kept_folder, verbose = verbose)
  }
  move_files(private_folder)
  if (dir.exists(tables_folder)) move_files(tables_folder)
  TRUE
}

# ---- The stages ----

#' @noRd
load_split <- function(saved, private_folder, verbose = TRUE) {
  # drawn once. A later run keeps the same surgeons for the test
  flags <- c("is_reserved", "is_calibration", "is_validation", "is_changed",
             "is_checked")
  comparison <- dplyr::select(saved$cases, -dplyr::any_of(flags))
  split_path <- file.path(private_folder, "split.csv")
  if (!file.exists(split_path)) {
    split <- split_surgeons(comparison)
    write_private(dplyr::select(split, "npi", "is_reserved"), "split.csv",
                  private_folder, FALSE, verbose)
    return(split)
  }
  drawn <- readr::read_csv(split_path, col_types = "cl")
  assertthat::assert_that(
    setequal(drawn$npi, comparison$npi),
    msg = "Stop. These aren't the surgeons who were split"
  )
  split_surgeons(comparison) |>
    dplyr::select(-"is_reserved") |>
    dplyr::inner_join(drawn, by = "npi", relationship = "one-to-one")
}

#' @noRd
learn_from_calibration <- function(saved, private_folder, tables_folder,
                                   verbose = TRUE) {
  stage_folder <- file.path(private_folder, "calibration")
  answers <- settle_stage(stage_folder, verbose = verbose)
  cases <- readr::read_csv(file.path(stage_folder, "cases.csv"),
                           col_types = readr::cols(npi = "c", board_id = "c"))
  write_private(answers$settled, "settled.csv", stage_folder,
                verbose = verbose)
  write_all_tables(
    list(agreement = answers$agreement,
         verified_clues = measure_verified_clues(saved$matched, cases,
                                                 answers$settled)),
    file.path(tables_folder, "calibration"), verbose
  )
}

#' @noRd
judge_test <- function(saved, split, volume_rows, known_rise, private_folder,
                       tables_folder, verbose = TRUE) {
  stage_folder <- file.path(private_folder, "test")
  answers <- settle_stage(stage_folder, verbose = verbose)
  drawn <- readr::read_csv(file.path(stage_folder, "cases.csv"),
                           col_types = readr::cols(npi = "c", board_id = "c"))
  cases <- draw_test_cases(split, sum(drawn$is_validation))
  assertthat::assert_that(
    setequal(cases$npi[cases$is_checked], drawn$npi[drawn$is_checked]),
    setequal(cases$npi[cases$is_validation], drawn$npi[drawn$is_validation]),
    msg = "Stop. The test isn't the one that was drawn"
  )
  write_private(answers$settled, "settled.csv", stage_folder,
                verbose = verbose)
  truth <- find_truth(answers$settled)
  old_pairs <- saved$matched$board_list |>
    dplyr::filter(!is.na(.data$old_npi)) |>
    dplyr::select(npi = "old_npi", "board_id")

  # accuracy first: it alone decides which matching is used
  accuracy_tables <- c(
    score_matching(dplyr::filter(cases, .data$is_reserved), truth, old_pairs,
                   verbose),
    list(agreement = answers$agreement,
         acceptance = count_acceptance(saved$matched$decisions))
  )
  write_all_tables(accuracy_tables, file.path(tables_folder, "accuracy"),
                   verbose)

  # then what every looked-up case, in both stages, would change
  calibration <- readr::read_csv(
    file.path(private_folder, "calibration", "settled.csv"),
    col_types = readr::cols(npi = "c", board_id = "c")
  )
  decisions <- apply_truth(
    saved$matched$decisions, dplyr::bind_rows(find_truth(calibration), truth),
    saved$matched$board_list
  )
  write_private(decisions, "decisions_after_review.csv", private_folder,
                verbose = verbose)
  after_tables <- build_validation_tables(
    saved$matched, decisions, compare_links(saved$matched, decisions,
                                            volume_rows),
    volume_rows, known_rise
  )
  write_all_tables(after_tables, file.path(tables_folder, "after_review"),
                   verbose)
  invisible(c(accuracy_tables, after_tables))
}

#' @noRd
count_acceptance <- function(decisions) {
  # how much the rule leaves open is reported apart from how right it is
  decisions |>
    dplyr::summarise(
      n_surgeons = dplyr::n(), n_accepted = sum(.data$decision == "Matched")
    ) |>
    dplyr::mutate(
      n_open = .data$n_surgeons - .data$n_accepted,
      pct_accepted = 100 * .data$n_accepted / .data$n_surgeons
    )
}

#' Take the checking of the new matching one stage further
#'
#' Works from the files that `run_npi_matching()` saved. "calibrate" draws the
#' surgeons who may be looked up now and leaves the others alone. "adjudicate"
#' checks that every look-up is accounted for and makes the two reviewers'
#' sheets. "account" writes the ledger, the precision and the discrepancies.
#' "learn" reads the older yes or no sheets. "freeze" fixes the rule. Only then does "test" draw the
#' sealed sample, and "judge" scores it. The rule passes only if at least 300
#' sampled links are settled and none is wrong. Nothing in the paper changes.
#'
#' @param stage "calibrate", "adjudicate", "account", "learn", "freeze", "test"
#'   or "judge".
#' @param volume_rows Tibble of physician-years from `sum_physician_years()`,
#'   used by "judge" alone.
#' @param known_rise The reported rise, in percentage points. It shows that the
#'   cohort is the paper's and never decides which matching is used.
#' @param private_folder The work folder's `npi_validation`, with names.
#' @param tables_folder The tables' `npi_validation`, with totals only.
#' @param code_folder The package's own folder, which holds `R/`.
#' @param n_calibration How many surgeons are drawn to measure the clues.
#' @param n_test How many accepted links are drawn for the sealed test.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Named list of tibbles with totals, each also written as a CSV.
#'   "freeze" returns the frozen rule.
#'
#' @importFrom assertthat assert_that is.string is.count
#' @importFrom dplyr filter select mutate bind_rows inner_join
#' @importFrom readr read_csv cols
#' @importFrom purrr iwalk map_lgl
#' @importFrom tidyr unnest
#'
#' @examples
#' \dontrun{
#' private_path <- "work_private/npi_validation"
#' tables_path <- "tables_2024/npi_validation"
#'
#' # Example 1: sheets for the calibration. The test surgeons aren't touched
#' advance_checks(
#'   stage = "calibrate", volume_rows = sling_years, known_rise = 16.4,
#'   private_folder = private_path, tables_folder = tables_path,
#'   code_folder = ".", n_calibration = 100, n_test = 360, verbose = TRUE
#' )$cases_to_look_up
#'
#' # Example 2: fix the points and limits for good, once calibration is read
#' advance_checks(
#'   stage = "freeze", volume_rows = sling_years, known_rise = 16.4,
#'   private_folder = private_path, tables_folder = tables_path,
#'   code_folder = ".", n_calibration = 100, n_test = 360, verbose = FALSE
#' )
#'
#' # Example 3: did the rule pass, after the sealed links were looked up?
#' advance_checks(
#'   stage = "judge", volume_rows = sling_years, known_rise = 16.4,
#'   private_folder = private_path, tables_folder = tables_path,
#'   code_folder = ".", n_calibration = 100, n_test = 360, verbose = TRUE
#' )$standard
#' }
#' @export
advance_checks <- function(stage = c("calibrate", "adjudicate", "account",
                                     "learn", "freeze", "test", "judge"),
                           volume_rows, known_rise, private_folder,
                           tables_folder, code_folder = ".",
                           n_calibration = 100, n_test = 360, verbose = TRUE) {
  stage <- match.arg(stage)
  check_verbose(verbose)
  assertthat::assert_that(
    assertthat::is.string(private_folder), assertthat::is.string(tables_folder),
    assertthat::is.string(code_folder), assertthat::is.count(n_calibration),
    assertthat::is.count(n_test)
  )
  log_step("Stage ", stage, ", files in ", private_folder, verbose = verbose)
  assertthat::assert_that(
    file.exists(file.path(private_folder, "matched.rds")),
    msg = paste("Run full first. Nothing in", private_folder)
  )
  if (stage == "freeze") {
    return(freeze_rule(private_folder, code_folder, verbose))
  }
  calibration_folder <- file.path(private_folder, "calibration")
  if (stage == "adjudicate") {
    return(write_all_tables(
      list(lookup_counts = start_adjudication(calibration_folder, verbose)),
      file.path(tables_folder, "calibration"), verbose
    ))
  }
  if (stage == "account") {
    return(account_for_cases(
      readRDS(file.path(private_folder, "matched.rds")), calibration_folder,
      file.path(tables_folder, "calibration"), verbose
    ))
  }
  if (stage %in% c("test", "judge")) {
    stop_unless_frozen(private_folder, code_folder)
  }
  saved <- readRDS(file.path(private_folder, "matched.rds"))
  split <- load_split(saved, private_folder, verbose)
  if (stage == "learn") {
    return(learn_from_calibration(saved, private_folder, tables_folder,
                                  verbose))
  }
  if (stage == "judge") {
    return(judge_test(saved, split, volume_rows, known_rise, private_folder,
                      tables_folder, verbose))
  }
  cases <- if (stage == "calibrate") {
    draw_calibration_cases(split, n_calibration)
  } else {
    draw_test_cases(split, n_test)
  }
  stage_name <- if (stage == "calibrate") "calibration" else "test"
  counts <- write_stage_sheets(saved$matched, cases,
                               file.path(private_folder, stage_name), verbose)
  write_all_tables(list(cases_to_look_up = counts),
                   file.path(tables_folder, stage_name), verbose)
}
