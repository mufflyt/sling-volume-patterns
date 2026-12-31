# Judging the looked-up matches, as LOOKUP_PROTOCOL.md version 3 sets out.
# Two reviewers judge apart. Nothing here changes the matching, the crosswalk
# or the paper. Files with names or numbers stay on this computer.

identity_outcomes <- c("confirmed", "incorrect", "ambiguous",
                       "insufficient evidence")
specialty_answers <- c("urogynecology", "general ob/gyn", "other", "not shown")
shown_certificates <- c("urogynecology", "general only", "not shown")
judgment_columns <- c("identity_outcome", "identity_source", "specialty_shown",
                      "specialty_source", "certificate_shown",
                      "certificate_source", "explanation")
adjudicator_files <- c("adjudicator_1.csv", "adjudicator_2.csv")
precision_parts <- c("Random 100", "Changed links",
                     "All accepted links, weighted")
fewest_for_a_percentage <- 10
discrepancy_kinds <- c(
  accepted_wrong = "The rule accepted a link that is incorrect",
  accepted_open = "The rule accepted a link that isn't settled",
  missed = "A confirmed match that the rule left open",
  old_wrong = "The old matching used a link that is incorrect",
  old_dropped = "A confirmed old link that the rule no longer accepts",
  urogyn_shown = "Certificate in urogynecology shown, general in the paper",
  only_general = "Only a general certificate shown, urogynecologist by the rule",
  reviewers = "The two reviewers differ"
)

# ---- Is every case accounted for? ----

#' @noRd
check_lookups <- function(lookups, evidence, drawn_cases) {
  stop_on_columns(names(lookups), c("case", "looked_up_on", "n_searches",
                                    "n_pages", "result", "reason"),
                  "lookups.csv")
  assertthat::assert_that(
    !anyDuplicated(lookups$case),
    msg = "Stop. lookups.csv has more than one row for a case"
  )
  n_absent <- length(setdiff(drawn_cases, lookups$case))
  assertthat::assert_that(
    n_absent == 0,
    msg = paste("Stop.", n_absent, ifelse(n_absent == 1, "case isn't",
                                          "cases aren't"), "in lookups.csv")
  )
  assertthat::assert_that(
    all(c(lookups$case, evidence$case) %in% drawn_cases),
    msg = "Stop. A case was looked up that wasn't drawn"
  )
  was_found <- lookups$result == "page saved"
  assertthat::assert_that(
    all(lookups$result %in% c("page saved", "nothing usable")),
    msg = "Stop. A result in lookups.csv is neither of the two allowed"
  )
  assertthat::assert_that(
    all(stringr::str_detect(lookups$looked_up_on,
                            "^\\d{4}-\\d{2}-\\d{2}$") %in% TRUE),
    msg = "Stop. lookups.csv has a row without its date, as 2026-12-29"
  )
  assertthat::assert_that(
    all(stringr::str_detect(lookups$reason[!was_found], "\\S") %in% TRUE),
    msg = "Stop. A look-up that found nothing gives no reason"
  )
  assertthat::assert_that(
    all(lookups$case[was_found] %in% evidence$case),
    msg = "Stop. A case marked page saved has no row in evidence.csv"
  )
  effort <- c(as.numeric(lookups$n_searches), as.numeric(lookups$n_pages))
  assertthat::assert_that(
    !anyNA(effort), all(effort >= 0 & effort <= 4),
    msg = "Stop. A case took more than four searches or four pages"
  )
  lookups
}

#' @noRd
list_decided_hosts <- function(sites) {
  # a site cell can hold words beside the address. A host in brackets is a
  # remark about another site, so it never decides anything
  sites |>
    dplyr::transmute(
      site_host = stringr::str_extract_all(
        stringr::str_remove_all(stringr::str_to_lower(.data$site),
                                "\\([^)]*\\)"),
        "\\b(?:[a-z0-9][a-z0-9-]*\\.)+[a-z]{2,}\\b"
      ),
      decision = dplyr::case_when(
        stringr::str_detect(stringr::str_to_lower(.data$decision),
                            "skip|aside|unclear") ~ "barred",
        stringr::str_detect(stringr::str_to_lower(.data$decision),
                            "not used") ~ "not used",
        !is.na(.data$decision) ~ "used",
        TRUE ~ "barred"
      )
    ) |>
    tidyr::unnest("site_host") |>
    dplyr::mutate(site_host = stringr::str_remove(.data$site_host,
                                                  "^www\\.")) |>
    dplyr::distinct()
}

#' @noRd
find_closest_decision <- function(one_host, decided_hosts) {
  # a hospital's directory can have its own terms, so the closest site counts
  covering <- decided_hosts |>
    dplyr::filter(purrr::map_lgl(.data$site_host, \(x) is_from(
      stringr::str_remove(one_host, "^www\\."), x
    )))
  if (nrow(covering) == 0) return("not checked")
  closest <- dplyr::filter(
    covering, nchar(.data$site_host) == max(nchar(.data$site_host))
  )
  if (nrow(closest) > 1) "two decisions" else closest$decision
}

#' @noRd
check_used_sites <- function(evidence, sites) {
  stop_on_columns(names(sites), c("site", "decision", "reason"),
                  "sites_checked.csv")
  decided_hosts <- list_decided_hosts(sites)
  decisions <- purrr::map_chr(unique(evidence$host), find_closest_decision,
                              decided_hosts)
  stop_on <- function(decision, problem) {
    n_sites <- sum(decisions == decision)
    assertthat::assert_that(
      n_sites == 0,
      msg = paste("Stop. evidence.csv has a page from a site", problem,
                  paste0("(", n_sites, " in all)"))
    )
  }
  stop_on("barred", "skipped or set aside")
  stop_on("two decisions", "that has two decisions. Settle it first")
  stop_on("not used", "marked not used. Its terms need a decision first")
  stop_on("not checked", "whose terms weren't checked")
  invisible(evidence)
}

# ---- The two reviewers ----

#' @noRd
make_adjudicator_sheet <- function(reviewer_sheet) {
  # both records and nothing about what the matching decided
  blank <- purrr::map(rlang::set_names(judgment_columns),
                      function(column) NA_character_)
  reviewer_sheet |>
    dplyr::select(-dplyr::any_of(c("same_person", "certificate_found",
                                   "source_used", "notes"))) |>
    dplyr::mutate(!!!blank)
}

#' @noRd
start_adjudication <- function(stage_folder, verbose = TRUE) {
  evidence <- check_evidence(read_sheet(stage_folder, "evidence.csv"))
  answer_key <- read_sheet(stage_folder, "answer_key.csv")
  lookups <- check_lookups(read_sheet(stage_folder, "lookups.csv"), evidence,
                           unique(answer_key$case))
  check_used_sites(evidence, readr::read_csv(
    file.path(stage_folder, "sites_checked.csv"),
    col_types = readr::cols(.default = "c")
  ))
  purrr::walk2(c("reviewer_1.csv", "reviewer_2.csv"), adjudicator_files,
               function(from_file, to_file) {
                 read_sheet(stage_folder, from_file) |>
                   make_adjudicator_sheet() |>
                   write_private(to_file, stage_folder, FALSE, verbose)
               })
  n_unhelpful <- sum(lookups$case[lookups$result == "nothing usable"] %in%
                       evidence$case)
  log_step(n_unhelpful, " cases marked nothing usable keep pages that were ",
           "read and don't name the surgeon", verbose = verbose)
  dplyr::count(lookups, .data$result, name = "n_cases")
}

#' @noRd
check_saved_source <- function(answers, answer_column, source_column, evidence,
                               needs_source, needs_outside, sheet_name) {
  # what is claimed must rest on a page saved for that same case
  claimed <- dplyr::filter(answers, .data[[answer_column]] %in% needs_source)
  if (nrow(claimed) == 0) return(invisible(answers))
  saved <- evidence |>
    dplyr::transmute(.data$case, .data$host, source_address =
                       stringr::str_to_lower(.data$source_address)) |>
    dplyr::distinct()
  used <- claimed |>
    dplyr::transmute(.data$case, .data$candidate, source_address =
                       stringr::str_split(dplyr::coalesce(
                         stringr::str_to_lower(.data[[source_column]]), "none"
                       ), "[;\\s]+")) |>
    tidyr::unnest("source_address") |>
    dplyr::filter(nzchar(.data$source_address)) |>
    dplyr::left_join(saved, by = c("case", "source_address"),
                     relationship = "many-to-one")
  assertthat::assert_that(
    !anyNA(used$host),
    msg = paste("Stop.", sheet_name, "names a source for", answer_column,
                "that isn't in evidence.csv, first in case",
                used$case[is.na(used$host)][1])
  )
  outside <- dplyr::summarise(
    used, is_enough = any(!is_from(.data$host, sources_behind_match)),
    .by = c("case", "candidate")
  )
  assertthat::assert_that(
    !needs_outside || all(outside$is_enough),
    msg = paste("Stop.", sheet_name, "decides on the match's own sources",
                "alone, first in case", outside$case[!outside$is_enough][1])
  )
  invisible(answers)
}

#' @noRd
check_one_person <- function(judged, sheet_name) {
  # one surgeon is at most one listed person
  by_case <- dplyr::summarise(
    dplyr::filter(judged, !is.na(.data$board_id)),
    n_confirmed = sum(.data$identity_outcome == "confirmed"),
    n_other = sum(!.data$identity_outcome %in% c("confirmed", "incorrect")),
    .by = "case"
  )
  assertthat::assert_that(
    all(by_case$n_confirmed <= 1),
    msg = paste("Stop.", sheet_name, "confirms two listed people for a surgeon")
  )
  assertthat::assert_that(
    !any(by_case$n_confirmed == 1 & by_case$n_other > 0),
    msg = paste("Stop.", sheet_name, "confirms one listed person. The others",
                "for that surgeon must then be incorrect")
  )
}

#' @noRd
read_adjudication <- function(sheet, answer_key, evidence, sheet_name) {
  stop_on_columns(names(sheet), c("case", "candidate", judgment_columns),
                  sheet_name)
  tidy_answer <- function(answer) {
    dplyr::na_if(stringr::str_to_lower(stringr::str_squish(answer)), "")
  }
  first_known <- function(answer) answer[!is.na(answer)][1]
  judged <- answer_key |>
    dplyr::left_join(
      dplyr::select(sheet, "case", "candidate",
                    dplyr::all_of(judgment_columns)),
      by = c("case", "candidate"), relationship = "one-to-one"
    ) |>
    dplyr::mutate(
      dplyr::across(c("identity_outcome", "specialty_shown",
                      "certificate_shown"), tidy_answer),
      identity_outcome = ifelse(is.na(.data$board_id), NA_character_,
                                .data$identity_outcome)
    ) |>
    dplyr::mutate(
      dplyr::across(c("specialty_shown", "specialty_source",
                      "certificate_shown", "certificate_source"), first_known),
      .by = "case"
    )
  check_words <- function(answers, allowed, column) {
    assertthat::assert_that(
      all(answers %in% allowed),
      msg = paste0("Stop. ", sheet_name, " has a ", column, " that is not one ",
                   "of: ", paste(allowed, collapse = ", "))
    )
  }
  shown_people <- dplyr::filter(judged, !is.na(.data$board_id))
  check_words(shown_people$identity_outcome, identity_outcomes,
              "identity_outcome")
  check_words(judged$specialty_shown, specialty_answers, "specialty_shown")
  check_words(judged$certificate_shown, shown_certificates,
              "certificate_shown")
  assertthat::assert_that(
    all(stringr::str_detect(shown_people$explanation, "\\S") %in% TRUE),
    msg = paste("Stop.", sheet_name, "has an outcome without an explanation")
  )
  check_one_person(judged, sheet_name)
  check_saved_source(judged, "identity_outcome", "identity_source", evidence,
                     c("confirmed", "incorrect"), TRUE, sheet_name)
  check_saved_source(judged, "specialty_shown", "specialty_source", evidence,
                     specialty_answers[1:3], FALSE, sheet_name)
  check_saved_source(judged, "certificate_shown", "certificate_source",
                     evidence, shown_certificates[1:2], FALSE, sheet_name)
  judged
}

#' @noRd
combine_reviewers <- function(first_judged, second_judged) {
  second_named <- second_judged |>
    dplyr::select(
      "case", "candidate", second_outcome = "identity_outcome",
      second_specialty = "specialty_shown",
      second_certificate = "certificate_shown",
      second_explanation = "explanation", second_source = "identity_source"
    )
  same_or <- function(first, second, otherwise) {
    ifelse(first == second, first, otherwise)
  }
  first_judged |>
    dplyr::rename(
      first_outcome = "identity_outcome", first_specialty = "specialty_shown",
      first_certificate = "certificate_shown",
      first_explanation = "explanation", first_source = "identity_source"
    ) |>
    dplyr::inner_join(second_named, by = c("case", "candidate"),
                      relationship = "one-to-one") |>
    dplyr::mutate(
      reviewers_differ = !is.na(.data$board_id) &
        .data$first_outcome != .data$second_outcome,
      identity_outcome = same_or(.data$first_outcome, .data$second_outcome,
                                 "ambiguous"),
      specialty_shown = same_or(.data$first_specialty, .data$second_specialty,
                                "reviewers differ"),
      certificate_shown = same_or(.data$first_certificate,
                                  .data$second_certificate, "reviewers differ")
    )
}

#' @noRd
summarise_cases <- function(pairs) {
  pairs |>
    dplyr::summarise(
      true_id = dplyr::first(
        .data$board_id[.data$identity_outcome %in% "confirmed"]
      ),
      case_outcome = dplyr::case_when(
        all(is.na(.data$board_id)) ~ "no listed person",
        any(.data$identity_outcome %in% "confirmed") ~ "confirmed",
        all(.data$identity_outcome %in% "incorrect") ~ "incorrect",
        any(.data$identity_outcome %in% "ambiguous") ~ "ambiguous",
        TRUE ~ "insufficient evidence"
      ),
      any_differ = any(.data$reviewers_differ), .by = "npi"
    ) |>
    dplyr::mutate(is_settled = .data$case_outcome %in%
                    c("confirmed", "incorrect"))
}

# ---- The figures ----

#' @noRd
join_parts <- function(parts) {
  # one part gives its exact interval. Several are weighted by their links and
  # their exact intervals are joined by the MOVER method
  parts <- dplyr::filter(parts, .data$n_links > 0)
  if (nrow(parts) == 0 || any(parts$n_judged < fewest_for_a_percentage)) {
    return(tibble::tibble(precision_pct = NA_real_, low_pct = NA_real_,
                          high_pct = NA_real_))
  }
  weight <- parts$n_links / sum(parts$n_links)
  share <- parts$n_right / parts$n_judged
  limits <- purrr::map2(parts$n_right, parts$n_judged, function(right, all) {
    stats::binom.test(right, all)$conf.int
  })
  low <- purrr::map_dbl(limits, 1)
  high <- purrr::map_dbl(limits, 2)
  joined <- sum(weight * share)
  tibble::tibble(
    precision_pct = 100 * joined,
    low_pct = 100 * (joined - sqrt(sum((weight * (share - low))^2))),
    high_pct = 100 * (joined + sqrt(sum((weight * (high - share))^2)))
  )
}

#' @noRd
estimate_precision <- function(link_cases, matching) {
  # one row a surgeon with a link. The random 100 and the changed links are
  # never thrown together. The weights are the links among all the surgeons
  link_cases <- dplyr::filter(link_cases, !is.na(.data$board_id))
  count_part <- function(rows, n_links, open_is_wrong) {
    judged <- if (open_is_wrong) rows else {
      dplyr::filter(rows, .data$identity_outcome %in%
                      c("confirmed", "incorrect"))
    }
    tibble::tibble(n_links, n_checked = nrow(rows), n_judged = nrow(judged),
                   n_right = sum(judged$identity_outcome %in% "confirmed"))
  }
  checked <- dplyr::filter(link_cases, .data$is_checked)
  random_rows <- dplyr::filter(checked, .data$is_calibration)
  changed_rows <- dplyr::filter(checked, .data$is_changed)
  unchanged_rows <- dplyr::filter(random_rows, !.data$is_changed)
  n_changed <- sum(link_cases$is_changed)
  purrr::map(c(FALSE, TRUE), function(open_is_wrong) {
    changed_part <- count_part(changed_rows, n_changed, open_is_wrong)
    parts <- list(
      count_part(random_rows, nrow(link_cases), open_is_wrong), changed_part,
      dplyr::bind_rows(
        count_part(unchanged_rows, nrow(link_cases) - n_changed, open_is_wrong),
        changed_part
      )
    )
    purrr::map2(parts, precision_parts, function(part_rows, part_name) {
      dplyr::bind_cols(
        tibble::tibble(
          matching, part = part_name,
          counted = ifelse(open_is_wrong, "Open links counted as wrong",
                           "Settled links only"),
          n_links_checked = sum(part_rows$n_checked),
          n_links_judged = sum(part_rows$n_judged),
          n_wrong = sum(part_rows$n_judged - part_rows$n_right)
        ),
        join_parts(part_rows)
      )
    }) |>
      dplyr::bind_rows()
  }) |>
    dplyr::bind_rows() |>
    dplyr::arrange(match(.data$part, precision_parts))
}

#' @noRd
share_with_interval <- function(n_yes, n_all) {
  if (n_all < fewest_for_a_percentage) return(rep(NA_real_, 3))
  100 * c(n_yes / n_all, stats::binom.test(n_yes, n_all)$conf.int)
}

#' @noRd
estimate_recall <- function(case_rows, accepted_column, matching) {
  # only among matches that could be confirmed. Recall for every certified
  # surgeon can't be known from these cases
  confirmed <- dplyr::filter(case_rows, .data$is_calibration,
                             !is.na(.data$true_id))
  n_accepted <- sum(confirmed[[accepted_column]] == confirmed$true_id,
                    na.rm = TRUE)
  found <- share_with_interval(n_accepted, nrow(confirmed))
  tibble::tibble(
    matching, measured = "Confirmed matches in the random 100, accepted",
    n_confirmed = nrow(confirmed), n_accepted, recall_pct = found[1],
    low_pct = found[2], high_pct = found[3]
  )
}

#' @noRd
measure_coverage <- function(case_rows) {
  describe <- function(rows, cases, with_interval) {
    found <- share_with_interval(sum(rows$is_settled), nrow(rows))
    if (!with_interval) found[2:3] <- NA_real_
    count_outcome <- function(outcome) sum(rows$case_outcome == outcome)
    tibble::tibble(
      cases, n_cases = nrow(rows), n_settled = sum(rows$is_settled),
      n_confirmed = count_outcome("confirmed"),
      n_incorrect = count_outcome("incorrect"),
      n_ambiguous = count_outcome("ambiguous"),
      n_insufficient = count_outcome("insufficient evidence"),
      n_no_listed_person = count_outcome("no listed person"),
      n_reviewers_differ = sum(rows$any_differ), pct_settled = found[1],
      low_pct = found[2], high_pct = found[3]
    )
  }
  dplyr::bind_rows(
    describe(case_rows, "All, not a random sample", FALSE),
    describe(dplyr::filter(case_rows, .data$is_calibration), "Random 100",
             TRUE),
    describe(dplyr::filter(case_rows, .data$is_changed), "Changed links",
             FALSE),
    describe(dplyr::filter(case_rows, .data$is_calibration, .data$is_changed),
             "In both", FALSE)
  )
}

#' @noRd
compare_evidence <- function(case_rows, lookups) {
  # sites that bar the look-ups may belong to some kinds of surgeons more than
  # others, and then the figures don't speak for everyone
  has_page <- lookups$result[match(case_rows$case, lookups$case)] %in%
    "page saved"
  is_accepted <- !is.na(case_rows$accepted_id)
  in_group <- function(group) case_rows$new_group %in% group
  list(
    "Every case" = rep(TRUE, nrow(case_rows)),
    "Random 100" = case_rows$is_calibration,
    "Changed links" = case_rows$is_changed,
    "Unchanged links" = !case_rows$is_changed,
    "Accepted by the rule" = is_accepted,
    "Left open by the rule" = !is_accepted,
    "Urogynecologist" = in_group(group_names[1]),
    "General OB/GYN" = in_group(group_names[2])
  ) |>
    purrr::imap(function(is_in, cases) {
      n_cases <- sum(is_in)
      n_page_saved <- sum(has_page & is_in)
      tibble::tibble(cases, n_cases, n_page_saved, pct_page_saved =
                       share_with_interval(n_page_saved, n_cases)[1])
    }) |>
    dplyr::bind_rows()
}

#' @noRd
find_discrepancies <- function(case_rows) {
  is_open <- !case_rows$is_settled
  flags <- list(
    accepted_wrong = case_rows$new_outcome %in% "incorrect",
    accepted_open = !is.na(case_rows$accepted_id) &
      !case_rows$new_outcome %in% c("confirmed", "incorrect"),
    missed = is.na(case_rows$accepted_id) & !is.na(case_rows$true_id),
    old_wrong = case_rows$old_outcome %in% "incorrect",
    old_dropped = case_rows$old_outcome %in% "confirmed" &
      !case_rows$new_outcome %in% "confirmed",
    urogyn_shown = case_rows$certificate_shown == "urogynecology" &
      case_rows$old_group == group_names[2],
    only_general = case_rows$certificate_shown == "general only" &
      case_rows$new_group == group_names[1],
    reviewers = case_rows$any_differ & is_open
  )
  purrr::map(names(flags), function(kind) {
    dplyr::mutate(case_rows[flags[[kind]], ],
                  discrepancy = discrepancy_kinds[[kind]])
  }) |>
    dplyr::bind_rows()
}

#' @noRd
join_case_facts <- function(pairs, cases, old_pairs) {
  outcome_of <- function(npi, board_id) {
    pairs$identity_outcome[match(paste(npi, board_id),
                                 paste(pairs$npi, pairs$board_id))]
  }
  shown <- dplyr::distinct(pairs, .data$case, .data$npi, .data$specialty_shown,
                           .data$certificate_shown)
  cases |>
    dplyr::mutate(
      accepted_id = ifelse(.data$decision == "Matched", .data$board_id, NA),
      old_id = old_pairs$board_id[match(.data$npi, old_pairs$npi)],
      new_outcome = outcome_of(.data$npi, .data$accepted_id),
      old_outcome = outcome_of(.data$npi, .data$old_id)
    ) |>
    dplyr::left_join(summarise_cases(pairs), by = "npi",
                     relationship = "one-to-one") |>
    dplyr::left_join(shown, by = "npi", relationship = "one-to-one")
}

#' @noRd
build_adjudication_ledger <- function(stage_folder, pairs, case_rows, lookups,
                                      evidence) {
  join_words <- function(words) paste(unique(words), collapse = " | ")
  pages <- dplyr::summarise(
    evidence, source_addresses = join_words(.data$source_address),
    read_on = join_words(.data$read_on),
    what_the_pages_say = join_words(.data$what_it_says), .by = "case"
  )
  records <- read_sheet(stage_folder, "reviewer_1.csv") |>
    dplyr::select(-dplyr::any_of(c("same_person", "certificate_found",
                                   "source_used", "notes", "surgeon_npi")))
  discrepancy_words <- dplyr::summarise(
    find_discrepancies(case_rows),
    discrepancies = join_words(.data$discrepancy), .by = "npi"
  )
  case_facts <- case_rows |>
    dplyr::select(
      "npi", "case_outcome", "is_settled", "is_calibration", "is_changed",
      "link_change", rule_decision = "decision", rule_accepted_id =
        "accepted_id", old_link_id = "old_id", "old_group", "new_group"
    )
  pairs |>
    dplyr::left_join(records, by = c("case", "candidate"),
                     relationship = "one-to-one") |>
    dplyr::left_join(
      dplyr::select(lookups, "case", "looked_up_on", "n_searches", "n_pages",
                    lookup_result = "result", lookup_reason = "reason"),
      by = "case", relationship = "many-to-one"
    ) |>
    dplyr::left_join(pages, by = "case", relationship = "many-to-one") |>
    dplyr::left_join(case_facts, by = "npi", relationship = "many-to-one") |>
    dplyr::left_join(discrepancy_words, by = "npi",
                     relationship = "many-to-one") |>
    dplyr::mutate(identity_outcome = dplyr::coalesce(.data$identity_outcome,
                                                     "no listed person")) |>
    dplyr::arrange(.data$case, .data$candidate)
}

#' @noRd
account_for_cases <- function(saved, stage_folder, tables_folder,
                              verbose = TRUE) {
  evidence <- check_evidence(read_sheet(stage_folder, "evidence.csv"))
  answer_key <- read_sheet(stage_folder, "answer_key.csv")
  lookups <- check_lookups(read_sheet(stage_folder, "lookups.csv"), evidence,
                           unique(answer_key$case))
  judged <- purrr::map(adjudicator_files, function(file_name) {
    read_adjudication(read_sheet(stage_folder, file_name), answer_key,
                      evidence, file_name)
  })
  pairs <- combine_reviewers(judged[[1]], judged[[2]])
  cases <- readr::read_csv(file.path(stage_folder, "cases.csv"),
                           col_types = readr::cols(npi = "c", board_id = "c"))
  assertthat::assert_that(
    setequal(cases$npi[cases$is_checked], answer_key$npi),
    msg = "Stop. The sheets aren't for the surgeons who were drawn"
  )
  old_pairs <- saved$matched$board_list |>
    dplyr::filter(!is.na(.data$old_npi)) |>
    dplyr::select(npi = "old_npi", "board_id")
  every_case <- join_case_facts(pairs, cases, old_pairs)
  case_rows <- dplyr::filter(every_case, .data$is_checked)
  ledger <- build_adjudication_ledger(stage_folder, pairs, case_rows, lookups,
                                      evidence)
  assertthat::assert_that(
    setequal(ledger$case, answer_key$case), nrow(ledger) == nrow(answer_key),
    msg = "Stop. The ledger doesn't account for every case"
  )
  write_private(ledger, "adjudication_ledger.csv", stage_folder,
                verbose = verbose)
  as_links <- function(id_column, outcome_column) {
    dplyr::mutate(every_case, board_id = .data[[id_column]],
                  identity_outcome = .data[[outcome_column]])
  }
  asked <- dplyr::filter(pairs, !is.na(.data$board_id))
  found <- find_discrepancies(case_rows)
  adjudication_tables <- list(
    coverage = measure_coverage(case_rows),
    evidence_by_group = compare_evidence(case_rows, lookups),
    precision = dplyr::bind_rows(
      estimate_precision(as_links("accepted_id", "new_outcome"),
                         "New matching"),
      estimate_precision(as_links("old_id", "old_outcome"), "Old matching")
    ),
    recall_among_confirmed = dplyr::bind_rows(
      estimate_recall(case_rows, "accepted_id", "New matching"),
      estimate_recall(case_rows, "old_id", "Old matching")
    ),
    discrepancies = tibble::tibble(
      discrepancy = unname(discrepancy_kinds),
      n_cases = purrr::map_int(unname(discrepancy_kinds), function(kind) {
        sum(found$discrepancy == kind)
      }),
      n_in_random_100 = purrr::map_int(unname(discrepancy_kinds), function(kind) {
        sum(found$discrepancy == kind & found$is_calibration)
      })
    ),
    shown_by_pages = dplyr::count(case_rows, .data$specialty_shown,
                                  .data$certificate_shown, name = "n_cases"),
    reviewer_agreement = tibble::tibble(
      n_matches = nrow(asked), n_same = sum(!asked$reviewers_differ),
      pct_same = 100 * mean(!asked$reviewers_differ)
    )
  )
  write_all_tables(adjudication_tables, tables_folder, verbose)
}
