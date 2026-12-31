# Reads a person's marks on the AI's answers and shows what they would change.
# It changes no file that is already there: not the ledger, a sheet, the
# matching or the paper.

what_if_names <- c(
  "As in the paper",
  "Confirmed certificates count in every year",
  "Confirmed certificates count from their year, if the page gave it"
)
mark_columns <- c(
  surgeon = "Surgeon", candidate = "Possible match",
  ai_same = "AI: same person?", ai_certificate = "AI: certificate",
  ai_year = "AI: certificate year", mark = "Do you agree?",
  own_answer = "Your answer, if not", marked_by = "Your name"
)

# ---- Read the marks ----

#' @noRd
read_marked_tab <- function(book_path) {
  # Numbers can rename a tab and put the table's name in the first row
  for (tab in openxlsx::getSheetNames(book_path)) {
    cells <- suppressWarnings(openxlsx::read.xlsx(
      book_path, sheet = tab, colNames = FALSE, skipEmptyRows = FALSE,
      skipEmptyCols = FALSE
    ))
    if (is.null(cells)) next
    has_header <- apply(cells, 1, function(one_row) {
      all(mark_columns %in% stringr::str_squish(one_row))
    })
    if (any(has_header)) {
      header_row <- which(has_header)[1]
      table_rows <- cells[-seq_len(header_row), , drop = FALSE]
      names(table_rows) <- make.unique(dplyr::coalesce(
        stringr::str_squish(unlist(cells[header_row, ])), "empty"
      ))
      return(tibble::as_tibble(table_rows) |>
               dplyr::filter(!is.na(.data$Surgeon)))
    }
  }
  NULL
}

#' @noRd
tidy_marks <- function(sheet_rows) {
  plain <- function(cell) {
    cell <- stringr::str_squish(stringr::str_replace_all(
      as.character(cell), "\u2019", "'"
    ))
    dplyr::na_if(cell, "")
  }
  whole <- function(cell) stringr::str_remove(cell, "\\.0+$")
  sheet_rows |>
    dplyr::select(dplyr::all_of(mark_columns)) |>
    dplyr::mutate(dplyr::across(dplyr::everything(), plain),
                  surgeon = whole(.data$surgeon),
                  ai_year = whole(.data$ai_year),
                  mark = stringr::str_to_sentence(.data$mark))
}

#' @noRd
read_marks <- function(book_path) {
  sheet_rows <- read_marked_tab(book_path)
  assertthat::assert_that(
    !is.null(sheet_rows),
    msg = "Stop. No tab of that file has the check sheet's columns"
  )
  tidy_marks(sheet_rows)
}

#' @noRd
find_marked_sheet <- function(sheet_folder) {
  book_paths <- list.files(sheet_folder, "^[^~].*\\.xlsx$", full.names = TRUE)
  is_marked <- purrr::map_lgl(book_paths, function(book_path) {
    sheet_rows <- read_marked_tab(book_path)
    !is.null(sheet_rows) && any(!is.na(tidy_marks(sheet_rows)$mark))
  })
  assertthat::assert_that(any(is_marked),
                          msg = "Stop. No marked sheet in that folder")
  assertthat::assert_that(
    sum(is_marked) == 1,
    msg = paste("Stop.", sum(is_marked), "marked sheets. Name the right one")
  )
  book_paths[is_marked]
}

#' @noRd
check_marks <- function(marked, original) {
  as_key <- function(rows) paste(rows$surgeon, rows$candidate)
  assertthat::assert_that(
    !anyDuplicated(as_key(marked)), setequal(as_key(marked), as_key(original)),
    msg = "Stop. The marked sheet's rows aren't those of the AI's copy"
  )
  original <- original[match(as_key(marked), as_key(original)), ]
  ai_columns_here <- c("ai_same", "ai_certificate", "ai_year")
  assertthat::assert_that(
    identical(as.list(marked[ai_columns_here]),
              as.list(original[ai_columns_here])),
    msg = "Stop. The AI's answers in the marked sheet were changed"
  )
  unknown <- !is.na(marked$mark) &
    !marked$mark %in% c("Agree", "Disagree", "Can't tell")
  assertthat::assert_that(
    !any(unknown),
    msg = paste("Stop.", sum(unknown), "marks aren't on the list")
  )
  invisible(marked)
}

# ---- What each row comes to ----

#' @noRd
settle_rows <- function(marked) {
  own <- stringr::str_to_lower(dplyr::coalesce(marked$own_answer, ""))
  marked |>
    dplyr::mutate(
      own_same = dplyr::case_when(
        stringr::str_detect(own, "^yes\\b") ~ "Yes",
        stringr::str_detect(own, "^no\\b(?! (page|cert|evid))") ~ "No",
        stringr::str_detect(own, "^can'?t tell") ~ "Can't tell"
      ),
      own_certificate = dplyr::case_when(
        stringr::str_detect(own, "general only") ~ "General only",
        stringr::str_detect(own, "not shown") ~ "Not shown",
        stringr::str_detect(own, "\\burogyn") ~ "Urogynecology"
      ),
      needs_reading = .data$mark %in% "Disagree" & is.na(.data$own_same),
      final_same = dplyr::case_when(
        .data$mark %in% "Agree" ~ .data$ai_same,
        .data$mark %in% "Disagree" ~
          dplyr::coalesce(.data$own_same, "Can't tell"),
        TRUE ~ "Can't tell"
      ),
      final_certificate = dplyr::case_when(
        .data$final_same == "Can't tell" ~ "Not settled",
        .data$mark %in% "Agree" ~ .data$ai_certificate,
        TRUE ~ dplyr::coalesce(.data$own_certificate, "Not settled")
      ),
      final_year = ifelse(
        .data$mark %in% "Agree" & .data$final_certificate == "Urogynecology",
        .data$ai_year, NA
      )
    )
}

#' @noRd
stop_if_two_people <- function(settled) {
  yes_counts <- dplyr::count(settled, .data$surgeon,
                             wt = .data$final_same == "Yes", name = "n_yes")
  assertthat::assert_that(
    all(yes_counts$n_yes <= 1),
    msg = "Stop. One surgeon is matched to two people"
  )
  invisible(settled)
}

#' @noRd
add_cases <- function(settled, sheet_key) {
  dplyr::left_join(
    settled,
    dplyr::transmute(sheet_key, surgeon = .data$surgeon_number,
                     case = as.integer(.data$case),
                     is_certificate = .data$is_certificate == "TRUE",
                     is_disagreement = .data$is_disagreement == "TRUE"),
    by = "surgeon", relationship = "many-to-one"
  )
}

# ---- The ledger's counts, before and after ----

#' @noRd
apply_person <- function(ledger, settled, sheet_key) {
  answers <- add_cases(settled, sheet_key)
  by_row <- match(paste(ledger$case, ledger$candidate),
                  paste(answers$case, answers$candidate))
  person_same <- answers$final_same[by_row]
  dplyr::mutate(ledger, identity_outcome = dplyr::case_when(
    is.na(.data$board_id) ~ .data$identity_outcome,
    person_same %in% "Yes" ~ "confirmed",
    person_same %in% "No" ~ "incorrect",
    TRUE ~ .data$identity_outcome
  ))
}

#' @noRd
count_after_person <- function(before, after) {
  count_one <- function(ledger, id_column, matching) {
    links <- ledger |>
      dplyr::filter(.data$is_calibration == "TRUE") |>
      dplyr::distinct(.data$case, board_id = .data[[id_column]]) |>
      dplyr::filter(!is.na(.data$board_id)) |>
      dplyr::left_join(
        dplyr::select(ledger, "case", "board_id", "identity_outcome"),
        by = c("case", "board_id"), relationship = "one-to-one"
      )
    n_right <- sum(links$identity_outcome %in% "confirmed")
    n_wrong <- sum(links$identity_outcome %in% "incorrect")
    interval <- share_with_interval(n_right, n_right + n_wrong)
    tibble::tibble(
      matching = matching, n_links = nrow(links),
      n_settled = n_right + n_wrong, n_wrong = n_wrong,
      precision_pct = interval[1], low_pct = interval[2],
      high_pct = interval[3]
    )
  }
  purrr::map(list(before = before, after = after), function(ledger) {
    dplyr::bind_rows(
      count_one(ledger, "old_link_id", "Paper's matching"),
      count_one(ledger, "rule_accepted_id", "New matching")
    )
  }) |>
    dplyr::bind_rows(.id = "when")
}

#' @noRd
count_outcomes <- function(before, after) {
  purrr::map(list(before = before, after = after), function(ledger) {
    ledger |>
      dplyr::summarise(
        outcome = dplyr::case_when(
          all(is.na(.data$board_id)) ~ "no listed person",
          any(.data$identity_outcome == "confirmed") ~ "confirmed",
          all(.data$identity_outcome == "incorrect") ~ "incorrect",
          any(.data$identity_outcome == "ambiguous") ~ "ambiguous",
          TRUE ~ "insufficient evidence"
        ),
        in_random_100 = any(.data$is_calibration == "TRUE"), .by = "case"
      ) |>
      dplyr::summarise(n_surgeons = dplyr::n(),
                       n_in_random_100 = sum(.data$in_random_100),
                       .by = "outcome")
  }) |>
    dplyr::bind_rows(.id = "when")
}

# ---- What the certificates would do to the paper ----

#' @noRd
find_moved <- function(settled, sheet_key, ledger) {
  add_cases(settled, sheet_key) |>
    dplyr::filter(.data$is_certificate, .data$final_same == "Yes",
                  .data$final_certificate == "Urogynecology") |>
    dplyr::inner_join(
      dplyr::distinct(ledger, .data$case, .data$npi, .data$is_calibration),
      by = "case", relationship = "one-to-one"
    ) |>
    dplyr::transmute(
      .data$npi, certificate_year = as.integer(.data$final_year),
      in_random_100 = .data$is_calibration == "TRUE"
    )
}

#' @noRd
compare_what_if <- function(volume_rows, moved) {
  first_year <- min(volume_rows$puf_year)
  last_year <- max(volume_rows$puf_year)
  dated <- dplyr::filter(moved, !is.na(.data$certificate_year))
  year_of <- dated$certificate_year[match(volume_rows$Rndrng_NPI, dated$npi)]
  move_rows <- function(is_moved) {
    dplyr::mutate(volume_rows, specialty_group = ifelse(
      is_moved & .data$specialty_group %in% obgyn_groups, "URPS (OB/GYN)",
      .data$specialty_group
    ))
  }
  list(
    volume_rows, move_rows(volume_rows$Rndrng_NPI %in% moved$npi),
    move_rows(!is.na(year_of) & volume_rows$puf_year >= year_of)
  ) |>
    rlang::set_names(what_if_names) |>
    purrr::map(share_by_year, years = c(first_year, last_year)) |>
    dplyr::bind_rows(.id = "version") |>
    dplyr::summarise(pct_first = dplyr::first(.data$pct),
                     pct_last = dplyr::last(.data$pct),
                     rise = .data$pct_last - .data$pct_first, .by = "version")
}

#' Show what a person's marks would change, and change nothing
#'
#' Reads the marked copy of the check sheet, stops if the AI's answers in it
#' were altered, and settles a case only where the person's mark says so. It
#' then counts the outcomes before and after, and works out the
#' urogynecologists' share of slings if the confirmed certificates counted.
#'
#' @param sheet_folder Folder with the ledger, the key and the AI's copy.
#' @param volume_rows Slings by surgeon, year and group, as the study uses
#'   them: `Rndrng_NPI`, `puf_year`, `specialty_group`, `n_services`.
#' @param known_rise The rise in the paper, in percentage points. The function
#'   stops if the unchanged data don't give it.
#' @param marked_path The marked Excel file. NULL looks for it in the folder.
#' @param verbose TRUE writes each step and table to the console, no names.
#' @return Invisibly, a list of tables without names or provider numbers.
#' @examples
#' \dontrun{
#' # 1. The file that was marked by hand
#' person_tables <- use_person_marks(
#'   sheet_folder = "calibration", volume_rows = volume_rows,
#'   known_rise = 16.4, marked_path = "~/Downloads/Marked.xlsx",
#'   verbose = TRUE
#' )
#' person_tables$what_if$version[1]
#' #> [1] "As in the paper"
#'
#' # 2. A marked file in the same folder, without messages
#' person_tables <- use_person_marks(
#'   sheet_folder = "calibration", volume_rows = volume_rows,
#'   known_rise = 16.4, marked_path = NULL, verbose = FALSE
#' )
#' names(person_tables)
#' #> [1] "marks" "outcomes" "precision" "moved" "what_if"
#'
#' # 3. Data that don't give the paper's rise stop the run
#' use_person_marks(
#'   sheet_folder = "calibration", volume_rows = volume_rows[1:10, ],
#'   known_rise = 16.4, marked_path = NULL, verbose = TRUE
#' )
#' #> Error: Stop. The rise isn't the 16.4 points already reported
#' }
#' @importFrom assertthat assert_that
#' @importFrom dplyr mutate
#' @export
use_person_marks <- function(sheet_folder, volume_rows, known_rise = 16.4,
                             marked_path = NULL, verbose = TRUE) {
  assertthat::assert_that(
    assertthat::is.string(sheet_folder), is.data.frame(volume_rows),
    assertthat::is.number(known_rise), assertthat::is.flag(verbose)
  )
  if (is.null(marked_path)) marked_path <- find_marked_sheet(sheet_folder)
  assertthat::assert_that(file.exists(marked_path),
                          msg = paste("Missing:", marked_path))
  log_step("Reading the marks in ", marked_path, verbose = verbose)
  marked <- read_marks(marked_path)
  check_marks(marked, read_marks(file.path(sheet_folder, ai_copy_name)))
  settled <- stop_if_two_people(settle_rows(marked))
  sheet_key <- readr::read_csv(file.path(sheet_folder, "check_sheet_key.csv"),
                               col_types = readr::cols(.default = "c"))
  ledger <- read_sheet(sheet_folder, "adjudication_ledger.csv")
  after <- apply_person(ledger, settled, sheet_key)
  moved <- find_moved(settled, sheet_key, ledger)
  what_if <- compare_what_if(volume_rows, moved)
  assertthat::assert_that(
    abs(what_if$rise[1] - known_rise) <= 0.06,
    msg = paste("Stop. The rise isn't the", known_rise,
                "points already reported")
  )
  person_tables <- list(
    marks = settled |>
      dplyr::mutate(mark = dplyr::coalesce(.data$mark, "Not marked")) |>
      dplyr::summarise(
        n_rows = dplyr::n(), n_with_a_name = sum(!is.na(.data$marked_by)),
        n_own_answer_unclear = sum(.data$needs_reading), .by = "mark"
      ),
    outcomes = count_outcomes(ledger, after),
    precision = count_after_person(ledger, after),
    moved = tibble::tibble(
      n_surgeons = nrow(moved),
      n_with_a_year = sum(!is.na(moved$certificate_year)),
      n_in_random_100 = sum(moved$in_random_100)
    ),
    what_if = what_if
  )
  purrr::iwalk(person_tables, function(table_rows, table_name) {
    log_table(table_rows, table_name, verbose)
  })
  log_step("No file was written or changed", verbose = verbose)
  invisible(person_tables)
}
