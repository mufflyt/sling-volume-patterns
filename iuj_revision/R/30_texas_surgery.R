# Texas outpatient surgery records: a supporting check on low-volume surgeons.
# Read TEXAS_PLAN.md first. The files stay on the Mac; only totals leave it.

#' @noRd
sling_code <- "57288"

#' @noRd
texas_surgeon_columns <- c("PHYSICIAN_1_UNIF_ID", "PHYSICIAN1_INDEX_NUMBER")

#' @noRd
texas_volume_levels <- c("1 to 10", "11 to 24", "25 or more")

#' @noRd
texas_age_bands <- c("Under 65", "65 or older")

# reading ----------------------------------------------------------------------

#' @noRd
name_texas_age <- function(age_code) {
  # 22 to 26 are the wider bands used for HIV and substance use visits
  dplyr::case_when(
    age_code %in% c(sprintf("%02d", 0:15), "22", "23", "24") ~ "Under 65",
    age_code %in% c(sprintf("%02d", 16:21), "25", "26") ~ "65 or older",
    TRUE ~ "Not given"
  )
}

#' @noRd
name_code_status <- function(surgeon_code) {
  dplyr::case_when(
    is.na(surgeon_code) | surgeon_code == "" ~ "no code",
    surgeon_code == "9999999998" ~ "hidden",
    surgeon_code == "9999999999" ~ "no code",
    TRUE ~ "shown"
  )
}

#' @noRd
find_texas_columns <- function(header_line, file_label) {
  file_columns <- stringr::str_split_1(header_line, "\t") |>
    stringr::str_remove_all("[\"\r]") |>
    stringr::str_squish() |>
    stringr::str_to_upper()
  surgeon_column <- intersect(texas_surgeon_columns, file_columns)
  procedure_columns <- stringr::str_subset(file_columns, "^PROC_CODE_\\d+$")
  absent_columns <- setdiff(
    c("SERVICE_QUARTER", "SEX_CODE", "PAT_AGE", "FIRST_PAYMENT_SRC"),
    file_columns
  )
  assertthat::assert_that(
    length(surgeon_column) == 1,
    msg = paste("Stop. No single surgeon column in", file_label)
  )
  assertthat::assert_that(
    length(absent_columns) == 0, length(procedure_columns) > 0,
    msg = paste("Stop.", file_label, "lacks expected columns:",
                paste(c(absent_columns, "or PROC_CODE"), collapse = ", "))
  )
  list(every = file_columns, surgeon = surgeon_column,
       procedures = procedure_columns)
}

#' @noRd
label_texas_visits <- function(visit_rows, file_columns) {
  has_code <- function(pattern) {
    purrr::map(file_columns$procedures, function(column_name) {
      stringr::str_detect(dplyr::coalesce(visit_rows[[column_name]], ""),
                          pattern)
    }) |>
      purrr::reduce(`|`)
  }
  visit_rows |>
    dplyr::transmute(
      service_quarter = .data$SERVICE_QUARTER,
      service_year = suppressWarnings(
        as.integer(stringr::str_sub(.data$SERVICE_QUARTER, 1, 4))
      ),
      surgeon_code = .data[[file_columns$surgeon]],
      code_status = name_code_status(.data$surgeon_code),
      surgeon_code = dplyr::if_else(.data$code_status == "shown",
                                    .data$surgeon_code, NA_character_),
      is_man = dplyr::coalesce(.data$SEX_CODE == "M", FALSE),
      is_woman = dplyr::coalesce(.data$SEX_CODE == "F", FALSE),
      age_band = name_texas_age(.data$PAT_AGE),
      is_medicare = dplyr::coalesce(
        .data$FIRST_PAYMENT_SRC %in% c("MA", "MB"), FALSE
      ),
      has_sling = has_code(paste0("^", sling_code, "$")),
      has_uterine = has_code("^58[1-4]\\d{2}$|^585[0-7]\\d$")
    )
}

#' @noRd
add_sling_cells <- function(sling_cells) {
  sling_cells |>
    dplyr::summarise(
      n_slings = sum(.data$n_slings),
      .by = c("surgeon_code", "service_year", "age_band", "is_medicare",
              "code_status")
    ) |>
    dplyr::arrange(.data$service_year, .data$surgeon_code, .data$code_status,
                   .data$age_band, .data$is_medicare)
}

#' @noRd
add_surgeon_rows <- function(surgeon_rows) {
  surgeon_rows |>
    dplyr::summarise(
      dplyr::across(c("n_visits", "n_men", "n_women", "n_uterine"), sum),
      .by = c("surgeon_code", "service_year")
    ) |>
    dplyr::arrange(.data$service_year, .data$surgeon_code)
}

#' @noRd
summarise_visits <- function(labeled_visits) {
  list(
    quarters = dplyr::count(labeled_visits, .data$service_quarter,
                            name = "n_visits"),
    sling_cells = labeled_visits |>
      dplyr::filter(.data$has_sling, !.data$is_man) |>
      dplyr::mutate(n_slings = 1) |>
      add_sling_cells(),
    surgeon_rows = labeled_visits |>
      dplyr::filter(.data$code_status == "shown") |>
      dplyr::summarise(
        n_visits = dplyr::n(), n_men = sum(.data$is_man),
        n_women = sum(.data$is_woman), n_uterine = sum(.data$has_uterine),
        .by = c("surgeon_code", "service_year")
      )
  )
}

#' @noRd
read_texas_quarter <- function(file_path, least_visits = 2e6,
                               chunk_rows = 250000, verbose = TRUE) {
  assertthat::assert_that(file.exists(file_path),
                          assertthat::is.count(chunk_rows))
  file_label <- basename(file_path)
  log_step("Reading ", file_label, verbose = verbose)
  file_columns <- find_texas_columns(readr::read_lines(file_path, n_max = 1),
                                     file_label)
  wanted_columns <- c("SERVICE_QUARTER", "SEX_CODE", "PAT_AGE",
                      "FIRST_PAYMENT_SRC", file_columns$surgeon,
                      file_columns$procedures)
  column_types <- purrr::map(rlang::set_names(wanted_columns),
                             \(x) readr::col_character())
  pieces <- list()
  readr::read_tsv_chunked(
    file_path, chunk_size = chunk_rows, skip = 1, quote = "", progress = FALSE,
    col_names = file_columns$every,
    col_types = do.call(readr::cols_only, column_types),
    callback = readr::SideEffectChunkCallback$new(function(visit_rows, start) {
      pieces[[length(pieces) + 1]] <<- visit_rows |>
        dplyr::select(dplyr::all_of(wanted_columns)) |>
        label_texas_visits(file_columns) |>
        summarise_visits()
      log_step("  read to row ", start + nrow(visit_rows) - 1,
               verbose = verbose)
    })
  )
  quarters <- purrr::map(pieces, "quarters") |>
    dplyr::bind_rows() |>
    dplyr::summarise(n_visits = sum(.data$n_visits), .by = "service_quarter")
  assertthat::assert_that(
    sum(quarters$n_visits) >= least_visits,
    msg = paste0("Stop. ", file_label, " has ", sum(quarters$n_visits),
                 " visits, which looks like a cut-off download.")
  )
  list(
    file_quarter = dplyr::slice_max(quarters, .data$n_visits, n = 1,
                                    with_ties = FALSE)$service_quarter,
    sling_cells = purrr::map(pieces, "sling_cells") |>
      dplyr::bind_rows() |>
      add_sling_cells(),
    surgeon_rows = purrr::map(pieces, "surgeon_rows") |>
      dplyr::bind_rows() |>
      add_surgeon_rows()
  )
}

#' @noRd
find_base_member <- function(zip_path) {
  base_member <- utils::unzip(zip_path, list = TRUE) |>
    dplyr::filter(stringr::str_detect(
      basename(.data$Name),
      stringr::regex("base.*\\.(txt|tab|tsv)$", ignore_case = TRUE)
    ))
  assertthat::assert_that(
    nrow(base_member) == 1,
    msg = paste("Stop. No single main file inside", basename(zip_path))
  )
  base_member
}

#' @noRd
list_texas_files <- function(texas_folder) {
  texas_files <- list.files(
    texas_folder, "(base.*\\.(txt|tab|tsv)|\\.zip)$", ignore.case = TRUE,
    full.names = TRUE
  )
  assertthat::assert_that(
    length(texas_files) > 0,
    msg = paste("Stop. No Texas files in", texas_folder)
  )
  texas_files
}

#' @noRd
is_zip <- function(file_path) {
  stringr::str_detect(stringr::str_to_lower(file_path), "\\.zip$")
}

#' @noRd
check_texas_header <- function(file_path) {
  if (is_zip(file_path)) {
    inside <- unz(file_path, find_base_member(file_path)$Name)
    on.exit(close(inside), add = TRUE)
    header_line <- readLines(inside, n = 1, warn = FALSE)
  } else {
    header_line <- readr::read_lines(file_path, n_max = 1)
  }
  find_texas_columns(header_line, basename(file_path))$surgeon
}

#' @noRd
summarise_texas_file <- function(file_path, work_folder, least_visits,
                                 verbose = TRUE) {
  # one small summary is kept for each file, so a stopped run can go on
  summary_path <- file.path(work_folder, paste0(
    basename(file_path), "_", file.size(file_path), ".rds"
  ))
  if (file.exists(summary_path)) {
    log_step("Using the saved summary of ", basename(file_path),
             verbose = verbose)
    return(readr::read_rds(summary_path))
  }
  text_path <- file_path
  if (is_zip(file_path)) {
    base_member <- find_base_member(file_path)
    stop_on_full_drive(base_member$Length, ask_free_space(work_folder), 5e9,
                       basename(file_path))
    unzip_folder <- tempfile("texas_", tmpdir = work_folder)
    dir.create(unzip_folder)
    # removes only the folder made on the line above
    on.exit(unlink(unzip_folder, recursive = TRUE), add = TRUE)
    text_path <- utils::unzip(file_path, files = base_member$Name,
                              exdir = unzip_folder, junkpaths = TRUE)
  }
  quarter_summary <- read_texas_quarter(text_path, least_visits,
                                        verbose = verbose)
  readr::write_rds(quarter_summary, summary_path)
  log_step("Saved a summary: ", summary_path, verbose = verbose)
  quarter_summary
}

#' @noRd
combine_texas_quarters <- function(quarter_summaries) {
  file_quarters <- purrr::map_chr(quarter_summaries, "file_quarter")
  assertthat::assert_that(
    !anyDuplicated(file_quarters),
    msg = paste("Stop. The same quarter was read twice:", paste(
      unique(file_quarters[duplicated(file_quarters)]), collapse = ", "
    ))
  )
  list(
    file_quarters = sort(file_quarters),
    sling_cells = purrr::map(quarter_summaries, "sling_cells") |>
      dplyr::bind_rows() |>
      add_sling_cells(),
    surgeon_rows = purrr::map(quarter_summaries, "surgeon_rows") |>
      dplyr::bind_rows() |>
      add_surgeon_rows()
  )
}

# gates ------------------------------------------------------------------------

#' @noRd
check_texas_coverage <- function(sling_cells, study_years, least_pct = 60) {
  by_year <- sling_cells |>
    dplyr::summarise(
      # the total comes last, because it replaces the column it adds up
      n_with_code = sum(.data$n_slings[.data$code_status == "shown"]),
      n_code_hidden = sum(.data$n_slings[.data$code_status == "hidden"]),
      n_slings = sum(.data$n_slings),
      .by = "service_year"
    ) |>
    dplyr::relocate("n_slings", .after = "service_year") |>
    dplyr::right_join(tibble::tibble(service_year = study_years),
                      by = "service_year") |>
    dplyr::mutate(
      dplyr::across(dplyr::starts_with("n_"), \(x) dplyr::coalesce(x, 0)),
      pct_shown = dplyr::if_else(.data$n_slings > 0,
                                 100 * .data$n_with_code / .data$n_slings, 0)
    ) |>
    dplyr::arrange(.data$service_year)
  list(by_year = by_year, passed = all(by_year$pct_shown >= least_pct))
}

#' @noRd
check_texas_codes <- function(surgeon_rows, study_years, least_visits = 20,
                              least_pct = 70) {
  by_pair <- purrr::map(utils::head(sort(study_years), -1), function(one_year) {
    busy_codes <- surgeon_rows |>
      dplyr::filter(.data$service_year == one_year,
                    .data$n_visits >= least_visits) |>
      dplyr::pull("surgeon_code")
    next_codes <- surgeon_rows |>
      dplyr::filter(.data$service_year == one_year + 1) |>
      dplyr::pull("surgeon_code")
    tibble::tibble(
      first_year = one_year, next_year = one_year + 1,
      n_surgeons = length(busy_codes),
      pct_kept = if (length(busy_codes) == 0) 0 else
        100 * mean(busy_codes %in% next_codes)
    )
  }) |>
    dplyr::bind_rows()
  list(by_pair = by_pair, passed = all(by_pair$pct_kept >= least_pct))
}

# question 1 -------------------------------------------------------------------

#' @noRd
best_year_slings <- function(sling_cells, chosen_years) {
  sling_cells |>
    dplyr::filter(.data$code_status == "shown",
                  .data$service_year %in% chosen_years) |>
    dplyr::summarise(n_slings = sum(.data$n_slings),
                     .by = c("surgeon_code", "service_year")) |>
    dplyr::summarise(best_year = max(.data$n_slings), .by = "surgeon_code")
}

#' @noRd
follow_texas_surgeons <- function(sling_cells, surgeon_rows,
                                  early_years = 2010:2011,
                                  late_years = 2016:2017) {
  status_levels <- c("11 or more slings", "1 to 10 slings",
                     "No slings, still operating", "Code not seen")
  late_codes <- surgeon_rows |>
    dplyr::filter(.data$service_year %in% late_years) |>
    dplyr::pull("surgeon_code")
  followed <- best_year_slings(sling_cells, early_years) |>
    dplyr::filter(.data$best_year >= 11) |>
    dplyr::select("surgeon_code") |>
    dplyr::left_join(best_year_slings(sling_cells, late_years),
                     by = "surgeon_code") |>
    dplyr::mutate(late_status = dplyr::case_when(
      .data$best_year >= 11 ~ status_levels[1],
      .data$best_year >= 1 ~ status_levels[2],
      .data$surgeon_code %in% late_codes ~ status_levels[3],
      TRUE ~ status_levels[4]
    ))
  counts <- followed |>
    dplyr::mutate(late_status = factor(.data$late_status, status_levels)) |>
    dplyr::count(.data$late_status, name = "n_surgeons", .drop = FALSE) |>
    dplyr::mutate(late_status = as.character(.data$late_status))
  n_below <- sum(counts$n_surgeons[-1])
  n_still_some <- counts$n_surgeons[2]
  interval <- if (n_below == 0) c(0, 1) else
    stats::binom.test(n_still_some, n_below)$conf.int
  list(counts = counts, main_number = tibble::tibble(
    n_below = n_below, n_still_some = n_still_some,
    pct_still_some = 100 * n_still_some / n_below,
    lower = 100 * interval[1], upper = 100 * interval[2]
  ))
}

#' @noRd
read_texas_follow <- function(lower, upper, pct_shown_late) {
  dplyr::case_when(
    lower > 50 ~ paste(
      "In Texas, most surgeons who fell below 11 still did some slings, so",
      "Medicare's files overstate how many stopped"
    ),
    upper < 25 & pct_shown_late >= 80 ~ paste(
      "In Texas, most surgeons who fell below 11 had no recorded slings, so",
      "falling below the line usually meant stopping"
    ),
    TRUE ~ "Texas can't settle it"
  )
}

# question 2 -------------------------------------------------------------------

#' @noRd
summarise_texas_volume <- function(sling_cells) {
  shown_cells <- dplyr::filter(sling_cells, .data$code_status == "shown")
  list(
    "All patients" = shown_cells,
    "Traditional Medicare only" = dplyr::filter(shown_cells, .data$is_medicare)
  ) |>
    dplyr::bind_rows(.id = "patients") |>
    dplyr::summarise(n_slings = sum(.data$n_slings),
                     .by = c("patients", "service_year", "surgeon_code")) |>
    dplyr::mutate(volume = cut(.data$n_slings, c(0, 10, 24, Inf),
                               texas_volume_levels)) |>
    dplyr::summarise(n_surgeons = dplyr::n(), n_slings = sum(.data$n_slings),
                     .by = c("patients", "service_year", "volume")) |>
    tidyr::complete(tidyr::nesting(patients, service_year), .data$volume,
                    fill = list(n_surgeons = 0, n_slings = 0)) |>
    dplyr::mutate(pct_slings = 100 * .data$n_slings / sum(.data$n_slings),
                  volume = as.character(.data$volume),
                  .by = c("patients", "service_year"))
}

# question 3 -------------------------------------------------------------------

#' @noRd
classify_texas_surgeons <- function(surgeon_rows, least_visits = 20) {
  surgeon_rows |>
    dplyr::summarise(
      dplyr::across(c("n_visits", "n_men", "n_women", "n_uterine"), sum),
      .by = "surgeon_code"
    ) |>
    dplyr::mutate(
      pct_men = 100 * .data$n_men / pmax(.data$n_men + .data$n_women, 1),
      practice_type = dplyr::case_when(
        .data$n_visits < least_visits ~ "Unclear",
        .data$pct_men >= 20 ~ "Urologist-like",
        .data$pct_men < 2 & .data$n_uterine >= 1 ~ "Gynecologist-like",
        TRUE ~ "Unclear"
      )
    ) |>
    dplyr::select("surgeon_code", "practice_type")
}

#' @noRd
calculate_texas_change <- function(surgeon_slings, times_drawn, unclear_as) {
  # percentage of slings by urologist-like surgeons, last year minus first
  is_urologist <- surgeon_slings$practice_type == "Urologist-like" |
    (unclear_as == "Urologist-like" & surgeon_slings$practice_type == "Unclear")
  is_counted <- unclear_as != "Left out" |
    surgeon_slings$practice_type != "Unclear"
  share_of <- function(n_slings) {
    drawn <- times_drawn * n_slings
    100 * sum(drawn[is_urologist & is_counted]) / sum(drawn[is_counted])
  }
  c(first = share_of(surgeon_slings$first),
    last = share_of(surgeon_slings$last))
}

#' @noRd
read_texas_shift <- function(lower, upper, if_urologist, if_gynecologist) {
  dplyr::case_when(
    upper < 0 & if_urologist < 0 & if_gynecologist < 0 ~ paste(
      "In Texas, slings also moved away from surgeons who practice like",
      "urologists"
    ),
    lower > 0 ~ "Texas doesn't show the shift",
    TRUE ~ "Texas can't settle it"
  )
}

#' @noRd
estimate_texas_shift <- function(sling_cells, surgeon_types, n_resamples = 1000,
                                 seed = 57288, first_year = 2010,
                                 last_year = 2017) {
  shown_cells <- sling_cells |>
    dplyr::filter(.data$code_status == "shown",
                  .data$service_year %in% c(first_year, last_year)) |>
    dplyr::left_join(surgeon_types, by = "surgeon_code") |>
    dplyr::mutate(practice_type = dplyr::coalesce(.data$practice_type,
                                                  "Unclear"))
  purrr::map(c("All ages", texas_age_bands), function(one_band) {
    surgeon_slings <- shown_cells |>
      dplyr::filter(one_band == "All ages" | .data$age_band == one_band) |>
      dplyr::summarise(
        first = sum(.data$n_slings[.data$service_year == first_year]),
        last = sum(.data$n_slings[.data$service_year == last_year]),
        .by = c("surgeon_code", "practice_type")
      ) |>
      dplyr::arrange(.data$surgeon_code)
    n_people <- nrow(surgeon_slings)
    if (n_people == 0) {
      return(tibble::tibble(age_band = one_band,
                            reading = "Texas can't settle it"))
    }
    once <- rep(1, n_people)
    shares <- calculate_texas_change(surgeon_slings, once, "Left out")
    change_if <- function(unclear_as) {
      unname(diff(calculate_texas_change(surgeon_slings, once, unclear_as)))
    }
    set.seed(seed)
    resampled <- purrr::map_dbl(seq_len(n_resamples), function(one_draw) {
      times_drawn <- tabulate(sample.int(n_people, replace = TRUE), n_people)
      diff(calculate_texas_change(surgeon_slings, times_drawn, "Left out"))
    })
    interval <- stats::quantile(resampled, c(0.025, 0.975), na.rm = TRUE,
                                names = FALSE)
    tibble::tibble(
      age_band = one_band, first_year = first_year, last_year = last_year,
      n_surgeons = n_people,
      pct_first = shares[["first"]], pct_last = shares[["last"]],
      change = shares[["last"]] - shares[["first"]],
      lower = interval[1], upper = interval[2],
      change_if_unclear_urologist = change_if("Urologist-like"),
      change_if_unclear_gynecologist = change_if("Gynecologist-like"),
    ) |>
      dplyr::mutate(reading = read_texas_shift(
        .data$lower, .data$upper, .data$change_if_unclear_urologist,
        .data$change_if_unclear_gynecologist
      ))
  }) |>
    dplyr::bind_rows()
}

# saving -----------------------------------------------------------------------

#' @noRd
hide_small_groups <- function(count_rows, count_column, group_columns) {
  # a count from 1 to 10 is hidden. If it is the only one hidden in its group,
  # the next smallest goes too, or subtraction would give it away
  number_columns <- names(count_rows) |>
    stringr::str_subset("^(n_|pct_)")
  count_rows |>
    dplyr::mutate(
      is_small = .data[[count_column]] %in% 1:10,
      size_order = dplyr::min_rank(dplyr::if_else(
        .data$is_small | .data[[count_column]] == 0, Inf,
        as.numeric(.data[[count_column]])
      )),
      is_hidden = .data$is_small |
        (sum(.data$is_small) == 1 & .data$size_order == 1 &
           .data[[count_column]] > 0),
      .by = dplyr::all_of(group_columns)
    ) |>
    dplyr::mutate(dplyr::across(
      dplyr::all_of(number_columns),
      \(x) dplyr::if_else(.data$is_hidden, NA_real_, as.numeric(x))
    )) |>
    dplyr::select(-"is_small", -"size_order", -"is_hidden")
}

#' @noRd
hide_small_numbers <- function(table_rows) {
  # for tables where each row stands alone
  table_rows |>
    dplyr::mutate(
      dplyr::across(dplyr::starts_with("n_"),
                    \(x) dplyr::if_else(x %in% 1:10, NA_real_, as.numeric(x))),
      dplyr::across(dplyr::starts_with("pct_"), \(x) round(x))
    )
}

#' @noRd
prepare_follow_tables <- function(followed, pct_shown_late) {
  counts <- hide_small_groups(followed$counts, "n_surgeons", character())
  main_number <- followed$main_number |>
    dplyr::mutate(reading = read_texas_follow(.data$lower, .data$upper,
                                              pct_shown_late))
  if (anyNA(counts$n_surgeons)) {
    # the two counts here would give a hidden one away
    main_number <- main_number |>
      dplyr::select(-"n_below", -"n_still_some") |>
      dplyr::mutate(dplyr::across(dplyr::where(is.numeric), \(x) round(x)))
  }
  list(follow = main_number, follow_counts = counts)
}

#' @noRd
stop_on_shared_folder <- function(folder_path) {
  assertthat::assert_that(
    !stringr::str_detect(
      normalizePath(folder_path, mustWork = FALSE),
      stringr::regex("dropbox|google drive|onedrive|icloud", ignore_case = TRUE)
    ),
    msg = paste("Stop. The state's terms keep these records on this computer,",
                "and this folder is shared online:", folder_path)
  )
}

#' @noRd
answer_texas_questions <- function(texas_records, study_years, n_resamples,
                                   seed, verbose) {
  coverage <- check_texas_coverage(texas_records$sling_cells, study_years)
  answers <- list(coverage = hide_small_numbers(coverage$by_year))
  if (!coverage$passed) {
    log_step("Gate 1 failed: too many surgeon codes are hidden. Only the ",
             "percentage shown is reported.", verbose = verbose)
    return(answers)
  }
  code_gate <- check_texas_codes(texas_records$surgeon_rows, study_years)
  answers$code_gate <- hide_small_numbers(code_gate$by_pair)
  if (code_gate$passed) {
    late_rows <- dplyr::filter(coverage$by_year,
                               .data$service_year %in% 2016:2017)
    answers <- c(answers, prepare_follow_tables(
      follow_texas_surgeons(texas_records$sling_cells,
                            texas_records$surgeon_rows),
      min(late_rows$pct_shown)
    ))
  } else {
    log_step("Gate 2 failed: the codes don't last from year to year, so ",
             "question 1 isn't answered.", verbose = verbose)
  }
  in_years <- dplyr::filter(texas_records$sling_cells,
                            .data$service_year %in% study_years)
  answers$volume <- summarise_texas_volume(in_years) |>
    hide_small_groups("n_surgeons", c("patients", "service_year"))
  answers$shift <- estimate_texas_shift(
    in_years, classify_texas_surgeons(texas_records$surgeon_rows),
    n_resamples, seed
  ) |>
    hide_small_numbers()
  answers
}

#' Check low-volume sling surgeons in Texas outpatient surgery records
#'
#' Reads the free Texas Outpatient Public Use Data File one quarter at a time
#' and asks whether surgeons who fall below 11 slings a year stop, or still do
#' a few. Two gates come first: most slings must show a surgeon's code, and the
#' codes must last from year to year. Surgeons are never identified. Every step
#' is logged to the console, and only group totals are saved.
#'
#' @param step One of \code{"check"} (reads column names, shows no counts),
#'   \code{"trial"} (two files, shows only the percentage of slings with a
#'   surgeon's code) or \code{"full"}.
#' @param texas_folder Folder with the state's files, zipped or not. They are
#'   never changed. It can't be a folder that is shared online.
#' @param tables_folder Folder for the tables of totals. They go in its
#'   \code{texas} subfolder, and in \code{texas/trial} for a trial.
#' @param work_folder Folder for one small summary of each file, so that a
#'   stopped run can go on. It holds surgeon codes, so it can't be a folder
#'   that is shared online.
#' @param least_visits Fewest visits a real quarter can have. A shorter file
#'   stops the run as a cut-off download.
#' @param n_resamples How many times surgeons are resampled for the intervals.
#' @param seed Seed that makes the resampling repeatable.
#' @param verbose \code{TRUE} logs every input, step and saved file.
#' @return \code{NULL} for a check. Otherwise a list of tables: always
#'   \code{coverage}, and for a full run that passes the gates also
#'   \code{code_gate}, \code{follow}, \code{follow_counts}, \code{volume} and
#'   \code{shift}. Counts from 1 to 10 are \code{NA}.
#' @importFrom assertthat assert_that is.count is.flag
#' @importFrom dplyr across all_of arrange bind_rows case_when coalesce count
#'   filter if_else left_join min_rank mutate pull relocate right_join select
#'   slice_max starts_with summarise transmute where
#' @importFrom purrr map map_chr map_dbl reduce walk iwalk
#' @importFrom readr read_lines read_rds read_tsv_chunked write_rds
#' @importFrom stringr regex str_detect str_remove_all str_split_1 str_squish
#'   str_sub str_subset str_to_lower str_to_upper
#' @importFrom tibble tibble
#' @importFrom tidyr complete nesting
#' @importFrom rlang set_names
#' @importFrom stats binom.test quantile
#' @importFrom utils head unzip
#' @examples
#' \dontrun{
#' # 1. Look at the column names only. No sling count is shown.
#' run_texas_check(
#'   step = "check",
#'   texas_folder = "/Volumes/drive/texas_outpatient",
#'   tables_folder = "tables_2024",
#'   work_folder = "/Volumes/drive/texas_work",
#'   least_visits = 2e6,
#'   n_resamples = 1000,
#'   seed = 57288,
#'   verbose = TRUE
#' )
#' # [09:00:00] op_1q2013.zip: surgeon column PHYSICIAN_1_UNIF_ID
#' # [09:00:01] Check passed for 37 files
#' # NULL
#'
#' # 2. Two quarters, to learn how many slings show a surgeon's code.
#' trial_tables <- run_texas_check(
#'   step = "trial",
#'   texas_folder = "/Volumes/drive/texas_outpatient",
#'   tables_folder = "tables_2024",
#'   work_folder = "/Volumes/drive/texas_work",
#'   least_visits = 2e6,
#'   n_resamples = 50,
#'   seed = 57288,
#'   verbose = TRUE
#' )
#' trial_tables$coverage
#' # made-up numbers:
#' #   service_year n_slings n_with_code n_code_hidden pct_shown
#' #           2009      900         700           180        78
#' #           2018      800         650           140        81
#'
#' # 3. Every quarter, quietly, with the answers to the three questions.
#' full_tables <- run_texas_check(
#'   step = "full",
#'   texas_folder = "/Volumes/drive/texas_outpatient",
#'   tables_folder = "tables_2024",
#'   work_folder = "/Volumes/drive/texas_work",
#'   least_visits = 2e6,
#'   n_resamples = 1000,
#'   seed = 57288,
#'   verbose = FALSE
#' )
#' full_tables$follow
#' # made-up numbers:
#' #   n_below n_still_some pct_still_some lower upper reading
#' #       100           60             60  49.7  69.7 Texas can't settle it
#' }
#' @export
run_texas_check <- function(step = "check", texas_folder,
                            tables_folder = "tables_2024",
                            work_folder, least_visits = 2e6,
                            n_resamples = 1000, seed = 57288,
                            verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    assertthat::is.string(step), step %in% c("check", "trial", "full"),
    assertthat::is.dir(texas_folder), assertthat::is.string(tables_folder),
    assertthat::is.string(work_folder), assertthat::is.count(least_visits),
    assertthat::is.count(n_resamples), assertthat::is.count(seed)
  )
  purrr::walk(c(texas_folder, work_folder), stop_on_shared_folder)
  log_step("Texas ", step, ". Files: ", texas_folder, ". Tables: ",
           tables_folder, ". Work folder: ", work_folder, ". Least visits: ",
           least_visits, ". Resamples: ", n_resamples, ". Seed: ", seed,
           verbose = verbose)
  texas_files <- list_texas_files(texas_folder)
  purrr::walk(texas_files, function(one_file) {
    log_step(basename(one_file), ": surgeon column ",
             check_texas_header(one_file), verbose = verbose)
  })
  if (step == "check") {
    log_step("Check passed for ", length(texas_files), " files",
             verbose = verbose)
    return(invisible(NULL))
  }
  dir.create(work_folder, recursive = TRUE, showWarnings = FALSE)
  chosen_files <- if (step == "trial") {
    unique(texas_files[c(1, length(texas_files))])
  } else {
    texas_files
  }
  texas_records <- purrr::map(chosen_files, summarise_texas_file, work_folder,
                              least_visits, verbose) |>
    combine_texas_quarters()
  if (step == "trial") {
    trial_years <- texas_records$file_quarters |>
      stringr::str_sub(1, 4) |>
      as.integer() |>
      unique()
    answers <- list(coverage = hide_small_numbers(
      check_texas_coverage(texas_records$sling_cells, trial_years)$by_year
    ))
  } else {
    study_years <- 2010:2017
    absent_quarters <- setdiff(
      paste0(rep(study_years, each = 4), "Q", 1:4), texas_records$file_quarters
    )
    assertthat::assert_that(
      length(absent_quarters) == 0,
      msg = paste("Stop. These quarters are missing:",
                  paste(absent_quarters, collapse = ", "))
    )
    if (!"2018Q1" %in% texas_records$file_quarters) {
      log_step("Note: 2018Q1 is absent, so late visits from 2017 are missed",
               verbose = verbose)
    }
    answers <- answer_texas_questions(texas_records, study_years, n_resamples,
                                      seed, verbose)
  }
  answers <- purrr::map(answers, \(table_rows) dplyr::mutate(
    table_rows, dplyr::across(dplyr::where(is.numeric), \(x) round(x, 1))
  ))
  save_folder <- file.path(tables_folder, "texas",
                           if (step == "trial") "trial" else "")
  purrr::iwalk(answers, function(table_rows, table_name) {
    log_table(table_rows, table_name, verbose)
    write_aggregate(table_rows, paste0(table_name, ".csv"), save_folder,
                    verbose)
  })
  log_step("Finished the Texas ", step, verbose = verbose)
  invisible(answers)
}
