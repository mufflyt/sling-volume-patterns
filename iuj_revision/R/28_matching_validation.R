# Runs NPI_MATCHING_PLAN.md as a read-only validation: freezes the inputs,
# compares the old links with the new, scores what the look-ups found and
# finds the lowest and highest possible rise. R/29 runs the look-ups in stages.
# Names, provider numbers and the ledger stay on this computer.

certificate_answers <- c("urogynecology", "general only", "none", "unclear")
check_stages <- c("calibrate", "adjudicate", "account", "learn", "freeze",
                  "test", "judge")
group_names <- c("Urogynecologist", "General OB/GYN")
open_names <- c("Open, a certified match is possible",
                "Open, nobody certified has the name")

# ---- Freeze ----

#' @noRd
hash_file <- function(file_path) {
  hash_program <- Sys.which(c("shasum", "sha256sum"))
  hash_program <- hash_program[nzchar(hash_program)][1]
  assertthat::assert_that(!is.na(hash_program),
                          msg = "Stop. No program here makes SHA-256 checksums")
  program_options <- if (names(hash_program) == "shasum") c("-a", "256")
  hash_line <- system2(hash_program, c(program_options, shQuote(file_path)),
                       stdout = TRUE)
  file_hash <- stringr::str_extract(hash_line[1], "[0-9a-f]{64}")
  assertthat::assert_that(!is.na(file_hash),
                          msg = paste("Stop. No checksum for",
                                      basename(file_path)))
  file_hash
}

#' @noRd
describe_files <- function(file_paths, item, with_hash = TRUE) {
  assertthat::assert_that(
    all(file.exists(file_paths)),
    msg = paste("Stop. Not found:",
                paste(basename(file_paths[!file.exists(file_paths)]),
                      collapse = ", "))
  )
  tibble::tibble(
    item, file_name = basename(file_paths),
    n_bytes = format(file.size(file_paths), big.mark = ",", trim = TRUE,
                     scientific = FALSE),
    changed_at = format(file.mtime(file_paths), "%Y-%m-%d %H:%M:%S",
                        tz = "UTC"),
    sha256 = if (with_hash) purrr::map_chr(file_paths, hash_file) else
      "Not computed: opened read-only"
  )
}

#' @noRd
freeze_inputs <- function(input_paths, roster_path, nppes_path,
                          code_folder = ".", verbose = TRUE) {
  log_step("Making checksums, a few minutes for the large files",
           verbose = verbose)
  code_paths <- c(
    file.path("R", list.files(file.path(code_folder, "R"), "\\.R$")),
    list.files(code_folder, "^run_.*\\.R$|_(PLAN|PROTOCOL)\\.md$")
  )
  assertthat::assert_that(
    "NPI_MATCHING_PLAN.md" %in% code_paths,
    msg = paste("Stop. The plan isn't in", code_folder)
  )
  frozen <- dplyr::bind_rows(
    describe_files(roster_path, "The board's list"),
    describe_files(input_paths$abog, "OB/GYN links used by the paper"),
    describe_files(input_paths$abu, "Urology links used by the paper"),
    describe_files(input_paths$cache, "Sling rows behind the cohort"),
    describe_files(nppes_path, "NPI registry"),
    describe_files(list.files(input_paths$doctor_archives, full.names = TRUE,
                              recursive = TRUE), "Medicare's doctor files"),
    describe_files(input_paths$medicare_database, "Medicare database", FALSE),
    describe_files(file.path(code_folder, code_paths), "Code and plans")
  )
  manuscript_path <- file.path(code_folder, "inputs", "frozen_manuscripts.csv")
  if (file.exists(manuscript_path)) {
    frozen <- dplyr::bind_rows(frozen, readr::read_csv(
      manuscript_path, col_types = readr::cols(.default = "c")
    ))
  }
  log_step("Frozen: ", nrow(frozen), " files", verbose = verbose)
  frozen
}

#' @noRd
stop_if_changed <- function(before, after, verbose = TRUE) {
  changed <- dplyr::anti_join(before, after, by = names(before))
  assertthat::assert_that(
    nrow(changed) == 0, nrow(before) == nrow(after),
    msg = paste("Stop. Changed since it was frozen:",
                paste(changed$file_name, collapse = ", "))
  )
  log_step("Every frozen file is unchanged", verbose = verbose)
  TRUE
}

# ---- Old links against new ----

#' @noRd
compare_links <- function(matched, decisions, volume_rows) {
  old_links <- matched$board_list |>
    dplyr::filter(!is.na(.data$old_npi)) |>
    dplyr::select(npi = "old_npi", old_board_id = "board_id")
  old_groups <- volume_rows |>
    dplyr::filter(.data$specialty_group %in% obgyn_groups) |>
    dplyr::summarise(old_group = ifelse(
      any(.data$specialty_group == "URPS (OB/GYN)"), group_names[1],
      group_names[2]
    ), .by = "Rndrng_NPI")
  has_old_link <- decisions$npi %in% old_links$npi
  is_same_person <- paste(decisions$npi, decisions$board_id) %in%
    paste(old_links$npi, old_links$old_board_id)
  is_matched <- decisions$decision == "Matched"
  decisions |>
    dplyr::inner_join(old_groups, by = c(npi = "Rndrng_NPI"),
                      relationship = "one-to-one") |>
    dplyr::mutate(
      link_change = dplyr::case_when(
        is_matched & is_same_person ~ "Same person as before",
        is_matched & has_old_link ~ "Another person than before",
        is_matched ~ "New link",
        has_old_link ~ "Old link no longer accepted",
        TRUE ~ "No link before or now"
      ),
      new_group = dplyr::case_when(
        .data$is_urogynecologist ~ group_names[1],
        !.data$is_urogynecologist ~ group_names[2],
        .data$could_be_certified ~ open_names[1], TRUE ~ open_names[2]
      ),
      group_changes = .data$new_group %in% group_names &
        .data$new_group != .data$old_group
    )
}

#' @noRd
cross_groups <- function(comparison) {
  # one row for each new group, one column for each old one
  tibble::tibble(new_group = c(group_names, open_names)) |>
    dplyr::mutate(
      was_urogynecologist = purrr::map_int(.data$new_group, function(group) {
        sum(comparison$new_group == group &
              comparison$old_group == group_names[1])
      }),
      was_general_obgyn = purrr::map_int(.data$new_group, function(group) {
        sum(comparison$new_group == group &
              comparison$old_group == group_names[2])
      })
    )
}

#' @noRd
describe_clues <- function(matched, comparison) {
  # missing clues leave more links open, perhaps more often in one group
  best_pairs <- matched$candidates |>
    dplyr::arrange(.data$npi, dplyr::desc(.data$points), .data$board_id) |>
    dplyr::distinct(.data$npi, .keep_all = TRUE)
  dplyr::select(comparison, "npi", "old_group", "decision") |>
    dplyr::left_join(
      dplyr::select(best_pairs, "npi", "certified_year", "graduation_year",
                    "place_clue", "initial_clue", "degree_clue"),
      by = "npi", relationship = "one-to-one"
    ) |>
    dplyr::summarise(
      pct_matched = 100 * mean(.data$decision == "Matched"),
      pct_with_place = 100 * mean(!.data$place_clue %in% c("Unknown", NA)),
      pct_with_certification_date = 100 * mean(!is.na(.data$certified_year)),
      pct_with_graduation = 100 * mean(!is.na(.data$graduation_year)),
      pct_with_middle = 100 * mean(!.data$initial_clue %in% c("Unknown", NA)),
      pct_with_degree = 100 * mean(!.data$degree_clue %in% c("Unknown", NA)),
      .by = "old_group"
    )
}

#' @noRd
compare_registry_specialty <- function(comparison, specialties) {
  # after the match only: does the registry show the subspecialty too?
  shows_it <- specialties$npi[
    specialties$taxonomy_code %in% c("207VF0040X", "2088F0040X")
  ]
  comparison |>
    dplyr::filter(.data$decision == "Matched") |>
    dplyr::summarise(
      pct_registry_shows_urogynecology =
        100 * mean(.data$npi %in% shows_it), .by = "new_group"
    )
}

#' @noRd
measure_namesakes <- function(board_list) {
  # difficult wrong pairs: one name, two people on the board's list
  namesakes <- dplyr::filter(board_list, .data$n_same_name > 1,
                             .data$n_same_name <= 40)
  if (nrow(namesakes) == 0) {
    return(tibble::tibble(clue = character(), n_names = integer(),
                          pct_agree = numeric()))
  }
  pairs <- dplyr::inner_join(namesakes, namesakes,
                             by = c("first_key", "last_key"),
                             relationship = "many-to-many",
                             suffix = c("_one", "_two")) |>
    dplyr::filter(.data$board_id_one < .data$board_id_two) |>
    dplyr::mutate(name_weight = 1 / dplyr::n(),
                  .by = c("first_key", "last_key"))
  share_agreeing <- function(clue, agrees) {
    known <- !is.na(agrees)
    tibble::tibble(
      clue,
      n_names = dplyr::n_distinct(pairs$first_key[known],
                                  pairs$last_key[known]),
      pct_agree = 100 * stats::weighted.mean(agrees[known],
                                             pairs$name_weight[known])
    )
  }
  first_letter <- function(words) substr(words, 1, 1)
  long_or_na <- function(words) ifelse(nchar(words) > 1, words, NA)
  # would one person's graduation, seven years earlier, fit the other's date?
  gap <- pairs$certified_year_one - pairs$certified_year_two + 7
  dplyr::bind_rows(
    share_agreeing("State", pairs$board_state_one == pairs$board_state_two),
    share_agreeing("City and state",
                   pairs$board_state_one == pairs$board_state_two &
                     pairs$board_city_one == pairs$board_city_two),
    share_agreeing("Middle initial", first_letter(pairs$middle_key_one) ==
                     first_letter(pairs$middle_key_two)),
    share_agreeing("Full middle name", long_or_na(pairs$middle_key_one) ==
                     long_or_na(pairs$middle_key_two)),
    share_agreeing("Degree", pairs$board_degree_one == pairs$board_degree_two),
    share_agreeing("Graduation would fit", gap >= 4 & gap <= 16)
  )
}

# ---- What it does to the study's answer ----

#' @noRd
regroup_surgeons <- function(volume_rows, certified_ids, general_ids) {
  # only OB/GYN groups are replaced; the urology board's list is untouched
  dplyr::mutate(volume_rows, specialty_group = dplyr::case_when(
    !.data$specialty_group %in% obgyn_groups ~ .data$specialty_group,
    .data$Rndrng_NPI %in% certified_ids ~ "URPS (OB/GYN)",
    .data$Rndrng_NPI %in% general_ids ~ "General OB/GYN",
    TRUE ~ .data$specialty_group
  ))
}

#' @noRd
share_by_year <- function(volume_rows, years) {
  volume_rows |>
    dplyr::filter(.data$puf_year %in% years) |>
    dplyr::summarise(
      pct = 100 * sum(.data$n_services[.data$specialty_group %in%
                                         urps_specialties]) /
        sum(.data$n_services),
      .by = "puf_year"
    ) |>
    dplyr::arrange(.data$puf_year)
}

#' @noRd
settled_ids <- function(comparison) {
  list(certified = comparison$npi[comparison$new_group == group_names[1]],
       general = comparison$npi[comparison$new_group == group_names[2]])
}

#' @noRd
compare_shares <- function(volume_rows, comparison) {
  settled <- settled_ids(comparison)
  list(
    `As in the paper` = volume_rows,
    `Settled links changed, open links as in the paper` =
      regroup_surgeons(volume_rows, settled$certified, settled$general)
  ) |>
    purrr::map(share_by_year, years = sort(unique(volume_rows$puf_year))) |>
    dplyr::bind_rows(.id = "version") |>
    dplyr::rename(year = "puf_year")
}

#' @noRd
find_open_contributions <- function(volume_rows, open_ids, first_year,
                                    last_year) {
  # what each open physician would add to the rise if certified
  year_total <- function(wanted_year) {
    sum(volume_rows$n_services[volume_rows$puf_year == wanted_year])
  }
  open_rows <- volume_rows |>
    dplyr::filter(.data$Rndrng_NPI %in% open_ids,
                  .data$specialty_group %in% obgyn_groups)
  tibble::tibble(npi = open_ids) |>
    dplyr::mutate(points_added = purrr::map_dbl(.data$npi, function(one_id) {
      services_in <- function(wanted_year) {
        sum(open_rows$n_services[open_rows$Rndrng_NPI == one_id &
                                   open_rows$puf_year == wanted_year])
      }
      100 * (services_in(last_year) / year_total(last_year) -
               services_in(first_year) / year_total(first_year))
    }))
}

#' Find the lowest and highest rise that the open links allow
#'
#' Each physician whose link is open is a urogynecologist in every year or in
#' none. The highest rise counts only those who would add to it, and the lowest
#' only those who would take from it.
#'
#' @param volume_rows Tibble with `Rndrng_NPI`, `puf_year`, `specialty_group`
#'   and `n_services`, one row a physician and year.
#' @param certified_ids NPIs settled as urogynecologists.
#' @param open_ids NPIs of the physicians whose group is not settled. Everyone
#'   else in an OB/GYN group counts as a general OB/GYN.
#' @param first_year,last_year The two years compared.
#' @param verbose Logical. Log the number of physicians and the limits?
#'
#' @return Tibble with one row: `n_open`, `lowest_rise` and `highest_rise`, in
#'   percentage points.
#'
#' @importFrom assertthat assert_that is.number
#' @importFrom dplyr filter mutate summarise case_when
#' @importFrom purrr map_dbl
#' @importFrom tibble tibble
#'
#' @examples
#' # physician 2 did more slings early, physician 3 did more late
#' toy_rows <- tibble::tibble(
#'   Rndrng_NPI = rep(c("1", "2", "3", "4"), times = 2),
#'   puf_year = rep(c(2013, 2023), each = 4),
#'   specialty_group = rep(c("URPS (OB/GYN)", "General OB/GYN",
#'                           "General OB/GYN", "Urology"), times = 2),
#'   n_services = c(20, 30, 10, 40, 40, 10, 30, 20)
#' )
#'
#' # Example 1: both open. All or none would show 20 points either way
#' limit_rise(volume_rows = toy_rows, certified_ids = "1",
#'            open_ids = c("2", "3"), first_year = 2013, last_year = 2023,
#'            verbose = FALSE)
#' #>   n_open lowest_rise highest_rise
#' #> 1      2           0           40
#'
#' # Example 2: only physician 3 is open
#' limit_rise(volume_rows = toy_rows, certified_ids = "1", open_ids = "3",
#'            first_year = 2013, last_year = 2023, verbose = FALSE)
#' #>   n_open lowest_rise highest_rise
#' #> 1      1          20           40
#'
#' # Example 3: nobody is open, so there is one answer
#' limit_rise(volume_rows = toy_rows, certified_ids = c("1", "2"),
#'            open_ids = character(), first_year = 2013, last_year = 2023,
#'            verbose = TRUE)
#' #>   n_open lowest_rise highest_rise
#' #> 1      0           0            0
#' @export
limit_rise <- function(volume_rows, certified_ids, open_ids, first_year = 2013,
                       last_year = 2023, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    is.data.frame(volume_rows), is.character(certified_ids),
    is.character(open_ids), assertthat::is.number(first_year),
    assertthat::is.number(last_year),
    all(c(first_year, last_year) %in% volume_rows$puf_year)
  )
  assertthat::assert_that(
    length(intersect(certified_ids, open_ids)) == 0, !anyDuplicated(open_ids),
    msg = "Stop. A physician is both settled and open, or listed twice"
  )
  log_step("Limits of the rise with ", length(open_ids), " open physicians",
           verbose = verbose)
  obgyn_ids <- unique(volume_rows$Rndrng_NPI[volume_rows$specialty_group %in%
                                               obgyn_groups])
  yearly <- regroup_surgeons(volume_rows, certified_ids,
                             setdiff(obgyn_ids, certified_ids)) |>
    share_by_year(c(first_year, last_year))
  settled_rise <- diff(yearly$pct)
  points_added <- find_open_contributions(volume_rows, open_ids, first_year,
                                          last_year)$points_added
  limits <- tibble::tibble(
    n_open = length(open_ids),
    lowest_rise = settled_rise + sum(pmin(points_added, 0)),
    highest_rise = settled_rise + sum(pmax(points_added, 0))
  )
  log_table(dplyr::select(limits, -"n_open"), "Lowest and highest rise",
            verbose)
  limits
}

#' @noRd
list_rise_limits <- function(volume_rows, comparison) {
  settled <- settled_ids(comparison)
  open_sets <- list(
    `Open links with a possible certified match` =
      comparison$npi[comparison$new_group == open_names[1]],
    `Every open link` =
      comparison$npi[comparison$new_group %in% open_names]
  )
  purrr::map(open_sets, function(open_ids) {
    limit_rise(volume_rows, settled$certified, open_ids,
               min(volume_rows$puf_year), max(volume_rows$puf_year), FALSE)
  }) |>
    dplyr::bind_rows(.id = "open_links") |>
    dplyr::mutate(n_open = mask_one_way(.data$n_open))
}

#' @noRd
count_affected_services <- function(volume_rows, comparison) {
  affected <- comparison |>
    dplyr::mutate(change = dplyr::case_when(
      .data$new_group == .data$old_group ~ NA_character_,
      TRUE ~ paste0(.data$old_group, " before, now: ", .data$new_group)
    )) |>
    dplyr::filter(!is.na(.data$change)) |>
    dplyr::select("npi", "change")
  volume_rows |>
    dplyr::filter(.data$specialty_group %in% obgyn_groups) |>
    dplyr::inner_join(affected, by = c(Rndrng_NPI = "npi"),
                      relationship = "many-to-one") |>
    dplyr::summarise(n_physicians = dplyr::n_distinct(.data$Rndrng_NPI),
                     n_services = sum(.data$n_services),
                     .by = c("puf_year", "change")) |>
    dplyr::arrange(.data$change, .data$puf_year) |>
    dplyr::transmute(
      year = .data$puf_year, .data$change,
      n_services = ifelse(.data$n_physicians < 11, "hidden",
                          as.character(.data$n_services)),
      n_physicians = ifelse(.data$n_physicians < 11, "<11",
                            as.character(.data$n_physicians))
    )
}

# ---- The sheets for the look-ups ----

#' @noRd
make_check_sheets <- function(matched, cases, seed = 57288, verbose = TRUE) {
  in_words <- function(values) {
    paste(sort(unique(values[!is.na(values)])), collapse = "; ")
  }
  checked_ids <- cases$npi[cases$is_checked]
  old_pairs <- matched$board_list |>
    dplyr::filter(.data$old_npi %in% checked_ids) |>
    dplyr::select(npi = "old_npi", "board_id")
  shown_pairs <- matched$candidates |>
    dplyr::filter(.data$npi %in% checked_ids,
                  .data$points >= match_rule[["dropped_below"]]) |>
    dplyr::select("npi", "board_id") |>
    dplyr::bind_rows(old_pairs) |>
    dplyr::distinct()
  # someone with no candidate is still looked up
  shown_pairs <- dplyr::bind_rows(
    shown_pairs, tibble::tibble(npi = setdiff(checked_ids, shown_pairs$npi))
  )
  set.seed(seed + 1)
  answer_key <- dplyr::slice_sample(shown_pairs, prop = 1) |>
    dplyr::mutate(case = match(.data$npi, unique(.data$npi))) |>
    dplyr::arrange(.data$case) |>
    dplyr::mutate(candidate = make_letters(dplyr::n()), .by = "case") |>
    dplyr::select("case", "candidate", "npi", "board_id")
  name_words <- dplyr::summarise(
    matched$surgeons$names, surgeon_names = in_words(stringr::str_squish(paste(
      .data$first_name, dplyr::coalesce(.data$middle_name, ""), .data$last_name
    ))), .by = "npi"
  )
  place_words <- dplyr::summarise(
    matched$surgeons$places, surgeon_places = in_words(
      stringr::str_squish(paste(dplyr::coalesce(.data$city, ""), .data$state))
    ), .by = "npi"
  )
  blank_sheet <- answer_key |>
    dplyr::left_join(name_words, by = "npi", relationship = "many-to-one") |>
    dplyr::left_join(place_words, by = "npi", relationship = "many-to-one") |>
    dplyr::left_join(matched$surgeons$facts, by = "npi",
                     relationship = "many-to-one") |>
    dplyr::left_join(matched$board_list, by = "board_id",
                     relationship = "many-to-one") |>
    dplyr::transmute(
      .data$case, .data$candidate, surgeon_npi = .data$npi,
      .data$surgeon_names, .data$surgeon_places,
      surgeon_degree = .data$degree, surgeon_graduated = .data$graduation_year,
      listed_name = .data$board_name, listed_city = .data$board_city,
      listed_state = .data$board_state, listed_degree = .data$board_degree,
      listed_obgyn_board_year = .data$certified_year,
      same_person = NA_character_, certificate_found = NA_character_,
      source_used = NA_character_, notes = NA_character_
    )
  in_case_order <- function(case_order) {
    dplyr::arrange(blank_sheet, match(.data$case, case_order), .data$candidate)
  }
  log_step("Cases for people to check: ", length(checked_ids),
           verbose = verbose)
  list(
    reviewer_1 = in_case_order(sample.int(max(answer_key$case))),
    reviewer_2 = in_case_order(sample.int(max(answer_key$case))),
    answer_key = answer_key
  )
}

#' @noRd
make_letters <- function(n_needed) {
  if (n_needed <= 26) return(LETTERS[seq_len(n_needed)])
  paste0("C", stringr::str_pad(seq_len(n_needed), 3, pad = "0"))
}

#' @noRd
read_answers <- function(sheet, answer_key, sheet_name) {
  tidy_answer <- function(answer) {
    dplyr::na_if(stringr::str_to_lower(stringr::str_squish(answer)), "")
  }
  first_known <- function(answer) answer[!is.na(answer)][1]
  answers <- answer_key |>
    dplyr::left_join(
      dplyr::select(sheet, "case", "candidate", "same_person",
                    "certificate_found", "source_used"),
      by = c("case", "candidate"), relationship = "one-to-one"
    ) |>
    dplyr::mutate(same_person = tidy_answer(.data$same_person)) |>
    dplyr::mutate(
      certificate_found = first_known(tidy_answer(.data$certificate_found)),
      source_used = first_known(tidy_answer(.data$source_used)), .by = "case"
    )
  assertthat::assert_that(
    all(answers$same_person[!is.na(answers$board_id)] %in% hand_check_answers),
    msg = paste("Stop.", sheet_name, "has a row where same_person is not yet",
                "yes, no or unclear")
  )
  assertthat::assert_that(
    all(answers$certificate_found %in% certificate_answers),
    msg = paste("Stop.", sheet_name, "has a case where certificate_found is",
                "not one of:", paste(certificate_answers, collapse = ", "))
  )
  assertthat::assert_that(
    !anyNA(answers$source_used),
    msg = paste("Stop.", sheet_name, "has a case with no source_used")
  )
  answers
}

#' @noRd
find_truth <- function(settled) {
  truth <- settled |>
    dplyr::summarise(
      n_yes = sum(.data$same_person %in% "yes"),
      any_unclear = any(.data$same_person %in% "unclear"),
      true_id = dplyr::first(.data$board_id[.data$same_person %in% "yes"]),
      certificate_found = dplyr::first(.data$certificate_found), .by = "npi"
    ) |>
    dplyr::mutate(is_known = .data$n_yes == 1 | !.data$any_unclear)
  assertthat::assert_that(all(truth$n_yes <= 1),
                          msg = "Stop. A surgeon has a yes for two candidates")
  truth
}

#' @noRd
count_right <- function(is_right, label) {
  # an exact interval, and the one-sided limit that the standard uses
  n_checked <- length(is_right)
  if (n_checked == 0) return(NULL)
  n_wrong <- sum(!is_right)
  interval <- stats::binom.test(n_checked - n_wrong, n_checked)$conf.int
  tibble::tibble(
    links = label, n_checked, n_wrong,
    precision_pct = 100 * (1 - n_wrong / n_checked),
    low_pct = 100 * interval[1], high_pct = 100 * interval[2],
    highest_wrong_pct = if (n_wrong == n_checked) 100 else
      100 * stats::qbeta(0.95, n_wrong + 1, n_checked - n_wrong)
  )
}

#' @noRd
estimate_old_precision <- function(judged, all_cases, old_pairs) {
  # changed old links were all checked; unchanged ones stand on the sample
  judged_old <- judged |>
    dplyr::filter(.data$npi %in% old_pairs$npi) |>
    dplyr::mutate(old_is_right = paste(.data$npi, .data$true_id) %in%
                    paste(old_pairs$npi, old_pairs$board_id))
  is_unchanged <- all_cases$link_change == "Same person as before"
  has_changed <- all_cases$npi %in% old_pairs$npi & !is_unchanged
  sampled <- dplyr::filter(judged_old, .data$is_validation,
                           .data$link_change == "Same person as before")
  changed <- dplyr::filter(judged_old, .data$link_change %in% c(
    "Another person than before", "Old link no longer accepted"
  ))
  if (nrow(sampled) == 0) return(NULL)
  changed_right <- if (nrow(changed) > 0) mean(changed$old_is_right) else 0
  weigh <- function(unchanged_right) {
    100 * (sum(is_unchanged) * unchanged_right +
             sum(has_changed) * changed_right) /
      (sum(is_unchanged) + sum(has_changed))
  }
  interval <- stats::binom.test(sum(sampled$old_is_right),
                                nrow(sampled))$conf.int
  tibble::tibble(
    links = "Old matching, weighted", n_checked = nrow(sampled) + nrow(changed),
    n_wrong = sum(!sampled$old_is_right) + sum(!changed$old_is_right),
    precision_pct = weigh(mean(sampled$old_is_right)),
    low_pct = weigh(interval[1]), high_pct = weigh(interval[2])
  )
}

#' Score both matchings against what people found
#'
#' Precision is the share of accepted links that people confirmed. The new
#' matching is judged on the random validation sample alone. The old one is
#' judged on the unchanged links in that sample and on every changed link,
#' weighted by how many there are of each. The rise plays no part.
#'
#' @param cases Tibble of surgeons, one row each, with the drawn links marked
#'   `is_validation`.
#' @param truth Tibble with `npi`, `true_id` (the right person on the list, NA
#'   if none), `is_known` and `certificate_found`, one row a checked surgeon.
#' @param old_pairs Tibble with `npi` and `board_id`, the old links.
#' @param verbose Logical. Log the tables?
#'
#' @return List of three tibbles: `precision`, with exact 95% intervals and
#'   `highest_wrong_pct`, the one-sided 95% limit; `groups`, how often the
#'   certificate people found agrees with the new group; and `standard`, with
#'   `meets_standard` and `reading`.
#'
#' @importFrom assertthat assert_that
#' @importFrom dplyr inner_join filter mutate bind_rows
#' @importFrom stats binom.test qbeta
#'
#' @examples
#' toy_cases <- tibble::tibble(
#'   npi = as.character(1:300), board_id = npi, decision = "Matched",
#'   link_change = "Same person as before", is_validation = TRUE,
#'   new_group = "General OB/GYN"
#' )
#' toy_truth <- tibble::tibble(npi = as.character(1:300), true_id = npi,
#'                             is_known = TRUE,
#'                             certificate_found = "general only")
#' toy_old <- toy_cases[c("npi", "board_id")]
#'
#' # Example 1: 300 settled links, none wrong. The rule just passes
#' score_matching(cases = toy_cases, truth = toy_truth, old_pairs = toy_old,
#'                verbose = FALSE)$standard$meets_standard
#' #> [1] TRUE
#'
#' # Example 2: one wrong link fails, whatever the size of the sample
#' one_wrong <- dplyr::mutate(toy_truth, true_id = ifelse(npi == "1", NA,
#'                                                        true_id))
#' score_matching(cases = toy_cases, truth = one_wrong, old_pairs = toy_old,
#'                verbose = FALSE)$precision$highest_wrong_pct[1]
#' #> [1] 1.571455
#'
#' # Example 3: 100 links can't show 99%, even with none wrong
#' score_matching(cases = toy_cases[1:100, ], truth = toy_truth[1:100, ],
#'                old_pairs = toy_old, verbose = TRUE)$standard$reading
#' #> [1] "Not shown to be accurate enough. Don't use it for the paper"
#' @export
score_matching <- function(cases, truth, old_pairs, verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(is.data.frame(cases), is.data.frame(truth),
                          is.data.frame(old_pairs))
  stop_on_columns(names(truth), c("npi", "true_id", "is_known",
                                  "certificate_found"), "What people found")
  check_table(dplyr::select(truth, "npi"), "npi", "npi", "What people found")
  judged <- dplyr::inner_join(cases, truth, by = "npi",
                              relationship = "one-to-one") |>
    dplyr::mutate(is_right = .data$is_known & !is.na(.data$true_id) &
                    .data$true_id == .data$board_id)
  sample_rows <- dplyr::filter(judged, .data$is_validation,
                               .data$decision == "Matched")
  assertthat::assert_that(nrow(sample_rows) > 0,
                          msg = "Stop. No accepted link has been checked")
  log_step("Accepted links checked: ", nrow(sample_rows), verbose = verbose)
  known_rows <- dplyr::filter(sample_rows, .data$is_known)
  in_group <- function(group) known_rows$new_group == group
  precision <- dplyr::bind_rows(
    count_right(known_rows$is_right, "New matching, random sample"),
    count_right(sample_rows$is_right,
                "New matching, unclear answers counted as wrong"),
    count_right(known_rows$is_right[in_group(group_names[1])],
                "New matching, urogynecologists"),
    count_right(known_rows$is_right[in_group(group_names[2])],
                "New matching, general OB/GYNs"),
    estimate_old_precision(dplyr::filter(judged, .data$is_known), cases,
                           old_pairs)
  )
  log_table(precision, "Precision", verbose)
  with_certificate <- dplyr::filter(known_rows,
                                    .data$certificate_found != "unclear")
  group_check <- purrr::map(group_names, function(group) {
    checked <- dplyr::filter(with_certificate, .data$new_group == group)
    count_right((checked$certificate_found == "urogynecology") ==
                  (group == group_names[1]), group)
  }) |>
    dplyr::bind_rows()
  log_table(group_check, "Certificate found by people", verbose)
  new_row <- precision[1, ]
  old_precision <- precision$precision_pct[
    precision$links == "Old matching, weighted"
  ]
  meets_standard <- new_row$n_checked >= min_settled && new_row$n_wrong == 0 &&
    (length(old_precision) == 0 || new_row$precision_pct >= old_precision)
  standard <- tibble::tibble(
    meets_standard,
    reading = ifelse(
      meets_standard, "Accurate enough to replace the old matching",
      "Not shown to be accurate enough. Don't use it for the paper"
    )
  )
  log_table(standard, "The standard set in advance", verbose)
  list(precision = precision, groups = group_check, standard = standard)
}

#' @noRd
measure_verified_clues <- function(matched, cases, settled) {
  # the first rates that rest on people, from the calibration sample only
  calibration_ids <- cases$npi[cases$is_calibration]
  judged_pairs <- settled |>
    dplyr::filter(.data$npi %in% calibration_ids,
                  .data$same_person %in% c("yes", "no")) |>
    dplyr::select("npi", "board_id", "same_person") |>
    dplyr::inner_join(matched$candidates, by = c("npi", "board_id"),
                      relationship = "one-to-one")
  c("place_clue", "timing_clue", "initial_clue", "degree_clue") |>
    purrr::map(function(clue_name) {
      judged_pairs |>
        dplyr::count(.data$same_person, outcome = .data[[clue_name]],
                     name = "n_pairs") |>
        dplyr::mutate(clue = clue_name)
    }) |>
    dplyr::bind_rows() |>
    dplyr::mutate(n_all = sum(.data$n_pairs),
                  .by = c("clue", "same_person")) |>
    dplyr::transmute(
      .data$clue, .data$outcome, right_pair = .data$same_person,
      pct = ifelse(.data$n_all < 11, "too few",
                   sprintf("%.1f", 100 * .data$n_pairs / .data$n_all))
    )
}

#' @noRd
apply_truth <- function(decisions, truth, board_list) {
  # what people found replaces what the rule decided, for the cases they checked
  listed_certificate <- board_list$is_urogynecologist[
    match(truth$true_id, board_list$board_id)
  ]
  settled_cases <- truth |>
    dplyr::mutate(
      settled_group = dplyr::case_when(
        .data$certificate_found != "unclear" ~
          .data$certificate_found == "urogynecology",
        TRUE ~ listed_certificate
      ),
      settled_decision = dplyr::case_when(
        .data$n_yes == 1 ~ "Matched",
        .data$certificate_found == "none" ~ "Confirmed not certified",
        .data$is_known & .data$certificate_found != "unclear" ~
          "Certified, but not on our list",
        TRUE ~ "Unresolved"
      )
    ) |>
    dplyr::select("npi", "true_id", "settled_group", "settled_decision")
  decisions |>
    dplyr::left_join(settled_cases, by = "npi", relationship = "one-to-one") |>
    dplyr::mutate(
      was_checked = !is.na(.data$settled_decision),
      decision = dplyr::coalesce(.data$settled_decision, .data$decision),
      board_id = ifelse(.data$was_checked, .data$true_id, .data$board_id),
      is_urogynecologist = ifelse(.data$was_checked, .data$settled_group,
                                  .data$is_urogynecologist),
      reason = ifelse(.data$was_checked, "Checked by people", .data$reason)
    ) |>
    dplyr::select(dplyr::all_of(names(decisions)))
}

# ---- From files to tables ----

#' @noRd
read_board_list <- function(roster_path, verbose = TRUE) {
  assertthat::assert_that(
    assertthat::is.string(roster_path), file.exists(roster_path),
    msg = paste("The board's list was not found:", roster_path)
  )
  log_step("Reading ", roster_path, verbose = verbose)
  # "NA" is also a surname, so only empty cells are missing in the names
  roster_rows <- readr::read_csv(
    roster_path, col_types = readr::cols(.default = readr::col_character()),
    na = ""
  ) |>
    dplyr::mutate(dplyr::across(-dplyr::any_of(c("first", "last")),
                                function(column) dplyr::na_if(column, "NA")))
  stop_on_columns(names(roster_rows), board_list_columns, "The board's list")
  # a copy with only matched people would hide everyone the old code missed
  pct_without <- 100 * mean(is.na(roster_rows$npi))
  assertthat::assert_that(
    pct_without > 1,
    msg = paste("Stop. This copy has only people who already have an NPI.",
                "Use the one that also has the people who were not matched")
  )
  log_step("People without an NPI in the old matching: ",
           round(pct_without, 1), "%", verbose = verbose)
  roster_rows
}

#' @noRd
find_obgyn_surgeons <- function(volume_rows) {
  sort(unique(volume_rows$Rndrng_NPI[
    volume_rows$specialty_group %in% obgyn_groups
  ]))
}

#' @noRd
gather_surgeons <- function(input_paths, nppes_path, surgeon_ids, years,
                            verbose = TRUE) {
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection))
  billing <- read_billing_clues(connection, surgeon_ids, years, verbose)
  doctor_rows <- read_doctor_archives(input_paths$doctor_archives, surgeon_ids,
                                      verbose)
  registry <- read_registry_clues(nppes_path, surgeon_ids, verbose)
  combine_surgeon_clues(registry, billing, doctor_rows, surgeon_ids, verbose)
}

#' @noRd
build_ledger <- function(matched, decisions, cases, frozen) {
  # every candidate, clue, point and reason, one row a pair
  decisions |>
    dplyr::select("npi", "decision", "reason", accepted_id = "board_id",
                  "lead") |>
    dplyr::left_join(
      dplyr::select(cases, "npi", "old_group", "new_group", "link_change",
                    "is_reserved", "is_changed"),
      by = "npi", relationship = "one-to-one"
    ) |>
    dplyr::left_join(
      dplyr::select(
        matched$candidates, "npi", "board_id", "board_name", "name_kind",
        "n_same_name", "board_state", "certified_year", "graduation_year",
        "npi_year", "place_clue", "timing_clue", "initial_clue",
        "degree_clue", "suffix_differs", "has_other_evidence", "name_points",
        "clue_points", "points", "held_because", "old_npi",
        listed_as_urogynecologist = "is_urogynecologist"
      ),
      by = "npi", relationship = "one-to-many"
    ) |>
    dplyr::mutate(
      was_old_link = .data$old_npi %in% .data$npi &
        .data$old_npi == .data$npi,
      plan_sha256 = dplyr::coalesce(frozen$sha256[
        match("NPI_MATCHING_PLAN.md", frozen$file_name)
      ], "Not found")
    ) |>
    dplyr::select(-"old_npi")
}

#' @noRd
build_validation_tables <- function(matched, decisions, comparison,
                                    volume_rows, known_rise) {
  shares <- compare_shares(volume_rows, comparison)
  rises <- dplyr::summarise(
    shares, rise = dplyr::last(.data$pct) - dplyr::first(.data$pct),
    .by = "version"
  )
  paper_rise <- rises$rise[rises$version == "As in the paper"]
  assertthat::assert_that(
    abs(paper_rise - known_rise) <= 0.06,
    msg = paste("Stop. With the old matching the rise is",
                round(paper_rise, 1), "points, not the", known_rise,
                "already reported")
  )
  list(
    decision_counts = count_masked(decisions$decision, "decision"),
    open_reasons = count_masked(
      dplyr::coalesce(decisions$reason, "Matched by the rule"), "reason"
    ),
    link_changes = count_masked(comparison$link_change, "link_change"),
    group_crossing = hide_small_table(
      cross_groups(comparison), c("was_urogynecologist", "was_general_obgyn")
    ),
    clue_coverage = describe_clues(matched, comparison),
    registry_specialty = compare_registry_specialty(
      comparison, matched$surgeons$specialties
    ),
    namesake_rates = measure_namesakes(matched$board_list) |>
      dplyr::mutate(n_names = mask_one_way(.data$n_names)),
    services_affected = count_affected_services(volume_rows, comparison),
    urogynecologist_shares = shares, rises = rises,
    rise_limits = list_rise_limits(volume_rows, comparison)
  )
}

#' @noRd
write_all_tables <- function(tables, tables_folder, verbose = TRUE) {
  purrr::iwalk(tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"), tables_folder,
                    verbose)
    log_table(table_rows, table_name, verbose)
  })
  tables
}

#' Test the new matching to the OB/GYN board's list beside the old one
#'
#' Runs NPI_MATCHING_PLAN.md as a read-only validation. The study's files are
#' frozen first and checked again at the end. No crosswalk, cohort or number in
#' the paper is changed. Files with names or provider numbers go to
#' `work_private/npi_validation` and stay on this computer. Totals go to
#' `tables_2024/npi_validation`.
#'
#' @param input_paths Named list from `default_input_paths()`.
#' @param roster_path Path to the board's list with the columns `abog_id`,
#'   `first`, `middle`, `last`, `suffix`, `honorific`, `city`, `state`,
#'   `startdate`, `sub1startdate`, `subspecialty` and `npi`. It must include
#'   the people whom the old matching could not link.
#' @param nppes_path Path to the unzipped `npidata_pfile_*.csv`.
#' @param step "check" (files and columns only), "trial" (100 surgeons),
#'   "full", or a later stage, which `advance_checks()` explains:
#'   "calibrate", "adjudicate", "account", "learn", "freeze", "test" and
#'   "judge".
#' @param known_totals Physicians and services already reported, or NULL.
#' @param known_rise The reported rise, in percentage points. It only shows
#'   that the cohort is the paper's, and never decides which matching is used.
#' @param n_calibration How many surgeons are drawn to measure the clues.
#' @param n_test How many accepted links are drawn for the sealed test.
#' @param short_names Path to a CSV with `short_name` and `full_name`.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Named list of tibbles with totals, each also written as a CSV.
#'   "check" returns TRUE.
#'
#' @importFrom assertthat assert_that is.string is.number is.count
#' @importFrom dplyr filter mutate summarise inner_join bind_rows
#' @importFrom purrr iwalk map
#' @importFrom readr read_csv read_csv_chunked
#' @importFrom DBI dbDisconnect dbGetQuery dbListFields
#'
#' @examples
#' \dontrun{
#' study_paths <- default_input_paths()
#' registry_path <- "npidata_pfile_20050523-20261213.csv"
#'
#' # Example 1: are the files and columns there? Nothing is matched
#' run_npi_matching(
#'   input_paths = study_paths, roster_path = "abog_list.csv",
#'   nppes_path = registry_path, step = "check",
#'   known_totals = c(1507, 139296), known_rise = 16.4, n_calibration = 100,
#'   n_test = 360, short_names = "inputs/common_short_names.csv",
#'   verbose = TRUE
#' )
#' #> [1] TRUE
#'
#' # Example 2: everyone, with the limits of the rise. Nobody is looked up
#' run_npi_matching(
#'   input_paths = study_paths, roster_path = "abog_list.csv",
#'   nppes_path = registry_path, step = "full",
#'   known_totals = c(1507, 139296), known_rise = 16.4, n_calibration = 100,
#'   n_test = 360, short_names = "inputs/common_short_names.csv",
#'   verbose = TRUE
#' )$rise_limits
#'
#' # Example 3: did the rule pass the sealed test? After the look-ups
#' run_npi_matching(
#'   input_paths = study_paths, roster_path = "abog_list.csv",
#'   nppes_path = registry_path, step = "judge",
#'   known_totals = c(1507, 139296), known_rise = 16.4, n_calibration = 100,
#'   n_test = 360, short_names = "inputs/common_short_names.csv",
#'   verbose = FALSE
#' )$standard
#' }
#' @export
run_npi_matching <- function(input_paths, roster_path, nppes_path,
                             step = c("check", "trial", "full",
                                      check_stages),
                             known_totals = c(1507, 139296),
                             known_rise = 16.4, n_calibration = 100,
                             n_test = 360,
                             short_names = "inputs/common_short_names.csv",
                             verbose = TRUE) {
  step <- match.arg(step)
  check_verbose(verbose)
  assertthat::assert_that(
    is.list(input_paths), assertthat::is.number(known_rise),
    assertthat::is.count(n_calibration), assertthat::is.count(n_test)
  )
  log_step("Step ", step, ": a read-only validation", verbose = verbose)
  private_folder <- file.path(input_paths$work_folder, "npi_validation")
  tables_folder <- file.path(input_paths$tables_folder, "npi_validation")
  study_years <- 2013:2023

  # Phase 1: the list, and the cohort already reported
  board_list <- clean_board_list(read_board_list(roster_path, verbose), verbose)
  volume_rows <- sum_physician_years(
    load_patient_rows(input_paths, known_totals, verbose)
  )
  surgeon_ids <- find_obgyn_surgeons(volume_rows)
  log_step("OB/GYNs to match: ", length(surgeon_ids), verbose = verbose)
  if (step == "check") {
    return(check_matching_files(input_paths, nppes_path, study_years, verbose))
  }
  # the package's own folder, one up from inputs/
  code_folder <- dirname(dirname(short_names))
  if (step %in% check_stages) {
    return(advance_checks(step, volume_rows, known_rise, private_folder,
                          tables_folder, code_folder, n_calibration, n_test,
                          verbose))
  }
  if (step == "trial") {
    set.seed(57288)
    surgeon_ids <- sort(sample(surgeon_ids, min(100, length(surgeon_ids))))
  } else {
    keep_earlier_run(private_folder, tables_folder, code_folder, verbose)
    frozen <- freeze_inputs(input_paths, roster_path, nppes_path, code_folder,
                            verbose)
  }

  # Phase 2: clues, points and decisions
  surgeons <- gather_surgeons(input_paths, nppes_path, surgeon_ids,
                              study_years, verbose)
  matched <- match_board_list(board_list, surgeons, short_names, verbose)
  if (step == "trial") {
    trial_counts <- list(decision_counts = count_masked(
      matched$decisions$decision, "decision"
    ))
    return(invisible(write_all_tables(
      trial_counts, file.path(tables_folder, "trial"), verbose
    )))
  }

  # Phase 3: old against new, and the cases people will check
  comparison <- compare_links(matched, matched$decisions, volume_rows)
  cases <- split_surgeons(comparison)
  tables <- build_validation_tables(matched, matched$decisions, comparison,
                                    volume_rows, known_rise)

  # Phase 4: private files, then totals, once nothing has changed underneath
  stop_if_changed(
    frozen, freeze_inputs(input_paths, roster_path, nppes_path, code_folder,
                          FALSE), verbose
  )
  save_private_files(matched, cases, frozen, volume_rows, private_folder,
                     verbose)
  tables$frozen_files <- frozen
  invisible(write_all_tables(tables, tables_folder, verbose))
}

#' @noRd
save_private_files <- function(matched, cases, frozen, volume_rows,
                               private_folder, verbose = TRUE) {
  open_ids <- cases$npi[cases$new_group %in% open_names]
  private_tables <- list(
    old_links = matched$board_list |>
      dplyr::filter(!is.na(.data$old_npi)) |>
      dplyr::select(npi = "old_npi", "board_id"),
    link_comparison = cases,
    ledger = build_ledger(matched, matched$decisions, cases, frozen),
    open_contributions = find_open_contributions(
      volume_rows, open_ids, min(volume_rows$puf_year),
      max(volume_rows$puf_year)
    ),
    frozen_files = frozen
  )
  purrr::iwalk(private_tables, function(private_rows, table_name) {
    write_private(private_rows, paste0(table_name, ".csv"), private_folder,
                  FALSE, verbose)
  })
  saveRDS(list(matched = matched, cases = cases),
          file.path(private_folder, "matched.rds"))
}

#' @noRd
check_matching_files <- function(input_paths, nppes_path, years,
                                 verbose = TRUE) {
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection))
  year_tables <- find_year_tables(connection, "service", years)
  purrr::walk(year_tables$table_name, function(table_name) {
    stop_on_columns(DBI::dbListFields(connection, table_name),
                    billing_columns, table_name)
  })
  assertthat::assert_that(
    assertthat::is.string(nppes_path), file.exists(nppes_path),
    msg = "The NPPES file was not found. Set MEDICAID_NPPES"
  )
  stop_on_columns(
    names(readr::read_csv(nppes_path, n_max = 0, show_col_types = FALSE)),
    c(unname(registry_columns),
      paste0("Provider License Number State Code_", 1:15),
      paste0("Healthcare Provider Taxonomy Code_", 1:15)), "The NPPES file"
  )
  assertthat::assert_that(
    dir.exists(input_paths$doctor_archives),
    msg = "The folder with Medicare's doctor files was not found"
  )
  log_step("Every file and column is there", verbose = verbose)
  TRUE
}

#' @noRd
read_sheet <- function(private_folder, file_name) {
  file_path <- file.path(private_folder, file_name)
  assertthat::assert_that(file.exists(file_path),
                          msg = paste("Run full first. Missing:", file_path))
  readr::read_csv(
    file_path, col_types = readr::cols(.default = readr::col_character())
  ) |>
    dplyr::mutate(case = as.integer(.data$case))
}

