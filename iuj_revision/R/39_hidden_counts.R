# Three added checks on counts that Medicare hides. Read HIDDEN_COUNTS_PLAN.md.
# Checks 1 and 2 estimate the hidden counts of the national specialty files from
# the payments, for group totals only. The idea comes from public code (MIT
# license) by Kurland and others, doi 10.5281/zenodo.23134875. Check 3 limits
# how many slings a generalist who still bills could have hidden.

#' @noRd
payment_column <- "NCH_PAYMENT_AMT"

#' @noRd
payment_folder <- "specialty_payments"

# ---- Checks 1 and 2: the national files ----

#' @noRd
parse_payment <- function(payment_text) {
  payment_text <- stringr::str_squish(dplyr::coalesce(payment_text, ""))
  is_absent <- payment_text %in% c("", "*", ".", "NA")
  payment <- suppressWarnings(
    as.numeric(stringr::str_remove_all(payment_text, "[,$]"))
  )
  assertthat::assert_that(!any(is.na(payment) & !is_absent),
                          msg = "Stop. A payment is not a number.")
  payment
}

#' Estimate the counts that Medicare hides from the payments it shows
#'
#' Medicare's public specialty file hides every count under 11 but still shows
#' what was paid. Within a year, specialty and kind of row, a hidden count is
#' its payment divided by the average payment in the rows that show a count,
#' never under 1 or over 10. The estimates are for group totals. Do not report
#' a single row.
#'
#' @param sling_cells Tibble of file rows with `year`, `PROVIDER_SPEC_CD`,
#'   `TYPE_OF_SERVICE_CD`, `HCPCS_INITIAL_MODIFIER_CD`,
#'   `HCPCS_SECOND_MODIFIER_CD`, `n_services` (`NA` when hidden) and
#'   `NCH_PAYMENT_AMT` (text).
#' @param verbose Logical. Log the inputs and the group totals to the console?
#'
#' @return `sling_cells` with `row_kind` ("Surgeon", "Assistant" or
#'   "Facility or other"), `specialty`, `payment`, `is_hidden`, `has_payment`
#'   and `estimated_services`.
#'
#' @importFrom assertthat assert_that is.flag
#' @importFrom dplyr case_match case_when coalesce filter mutate summarise
#' @importFrom rlang .data
#' @importFrom stringr str_remove_all str_squish
#'
#' @examples
#' toy_cells <- tibble::tibble(
#'   year = 2012L, PROVIDER_SPEC_CD = c("34", "34", "16", "16"),
#'   TYPE_OF_SERVICE_CD = "2", HCPCS_INITIAL_MODIFIER_CD = NA_character_,
#'   HCPCS_SECOND_MODIFIER_CD = NA_character_,
#'   n_services = c(20, NA, 30, NA),
#'   NCH_PAYMENT_AMT = c("10000", "2000", "18000", "600")
#' )
#' # Example 1: urologists are paid 500 a sling, so 2,000 is 4 slings
#' estimate_hidden_counts(sling_cells = toy_cells,
#'                        verbose = FALSE)$estimated_services
#' #> [1] 20  4 30  1
#'
#' # Example 2: a very large payment still means 10 slings at most
#' estimate_hidden_counts(
#'   sling_cells = dplyr::mutate(
#'     toy_cells, NCH_PAYMENT_AMT = c("10000", "99000", "18000", "600")
#'   ), verbose = FALSE
#' )$estimated_services
#' #> [1] 20 10 30  1
#'
#' # Example 3: a hidden payment gets the average of its group, here 4, and
#' # the group totals are logged
#' estimate_hidden_counts(
#'   sling_cells = dplyr::bind_rows(
#'     toy_cells, dplyr::mutate(toy_cells[2, ], NCH_PAYMENT_AMT = "*")
#'   ), verbose = TRUE
#' )$estimated_services
#' #> [1] 20  4 30  1  4
#' @export
estimate_hidden_counts <- function(sling_cells, verbose = TRUE) {
  assertthat::assert_that(
    is.data.frame(sling_cells), nrow(sling_cells) > 0,
    assertthat::is.flag(verbose),
    all(c("year", "PROVIDER_SPEC_CD", "TYPE_OF_SERVICE_CD",
          "HCPCS_INITIAL_MODIFIER_CD", "HCPCS_SECOND_MODIFIER_CD",
          "n_services", payment_column) %in% names(sling_cells))
  )
  log_step("Inputs: ", nrow(sling_cells), " rows, ",
           sum(is.na(sling_cells$n_services)), " with a hidden count",
           verbose = verbose)
  estimated <- sling_cells |>
    dplyr::mutate(
      is_assistant = .data$TYPE_OF_SERVICE_CD == "8" |
        dplyr::coalesce(.data$HCPCS_INITIAL_MODIFIER_CD, "") %in%
          assistant_modifiers |
        dplyr::coalesce(.data$HCPCS_SECOND_MODIFIER_CD, "") %in%
          assistant_modifiers,
      row_kind = dplyr::case_when(
        .data$is_assistant ~ "Assistant",
        .data$TYPE_OF_SERVICE_CD == "2" ~ "Surgeon",
        TRUE ~ "Facility or other"
      ),
      specialty = dplyr::case_match(
        .data$PROVIDER_SPEC_CD, "34" ~ "Urology", c("16", "98") ~ "OB/GYN",
        .default = "Other"
      ),
      payment = parse_payment(.data[[payment_column]]),
      is_hidden = is.na(.data$n_services),
      has_payment = !is.na(.data$payment),
      is_priced = !.data$is_hidden & .data$has_payment
    ) |>
    dplyr::mutate(
      own_paid = sum(.data$payment[.data$is_priced]),
      own_counted = sum(.data$n_services[.data$is_priced]),
      .by = c("year", "row_kind", "specialty")
    ) |>
    dplyr::mutate(
      kind_paid = sum(.data$payment[.data$is_priced]),
      kind_counted = sum(.data$n_services[.data$is_priced]),
      .by = c("year", "row_kind")
    )
  # the two specialties of the paper need their own average. Other rows only
  # serve the check against the national total, so they may borrow one
  is_studied <- estimated$row_kind == "Surgeon" & estimated$specialty != "Other"
  assertthat::assert_that(
    !any(is_studied & estimated$is_hidden & estimated$own_counted == 0),
    msg = "Stop. A specialty has hidden counts but no shown count in a year."
  )
  estimated <- estimated |>
    dplyr::mutate(
      average_payment = dplyr::case_when(
        .data$own_paid > 0 ~ .data$own_paid / .data$own_counted,
        .data$kind_paid > 0 ~ .data$kind_paid / .data$kind_counted,
        TRUE ~ NA_real_
      ),
      estimated_services = dplyr::if_else(
        .data$is_hidden,
        pmin(10, pmax(1, .data$payment / .data$average_payment)),
        .data$n_services
      )
    ) |>
    dplyr::mutate(
      group_average = mean(
        .data$estimated_services[.data$is_hidden], na.rm = TRUE
      ),
      .by = c("year", "row_kind", "specialty")
    ) |>
    dplyr::mutate(
      # nothing to go by at all: the middle of 1 to 10, as in the paper
      estimated_services = dplyr::coalesce(
        .data$estimated_services,
        dplyr::if_else(is.nan(.data$group_average), 5, .data$group_average)
      )
    ) |>
    dplyr::select(-"is_assistant", -"is_priced", -"kind_paid", -"kind_counted",
                  -"average_payment", -"group_average")
  log_step("Output: ", round(sum(estimated$n_services, na.rm = TRUE)),
           " shown services and an estimated ",
           round(sum(estimated$estimated_services[estimated$is_hidden])),
           " hidden ones", verbose = verbose)
  estimated
}

#' @noRd
test_on_shown_rows <- function(estimated, smallest = 11, largest = 20,
                               allowed_gap = 0.2) {
  # pretend a small shown count is hidden: its own payment is taken out of the
  # average first, or the test would flatter the estimate
  estimated |>
    dplyr::filter(.data$row_kind == "Surgeon", .data$specialty != "Other",
                  !.data$is_hidden, .data$has_payment,
                  .data$n_services >= smallest, .data$n_services <= largest) |>
    dplyr::mutate(
      other_average = (.data$own_paid - .data$payment) /
        (.data$own_counted - .data$n_services),
      guessed_services = .data$payment / .data$other_average
    ) |>
    dplyr::filter(is.finite(.data$guessed_services)) |>
    dplyr::summarise(
      n_rows = dplyr::n(), true_services = sum(.data$n_services),
      estimated_over_true = sum(.data$guessed_services) /
        sum(.data$n_services), .by = "specialty"
    ) |>
    dplyr::mutate(
      is_close = abs(.data$estimated_over_true - 1) <= allowed_gap
    ) |>
    dplyr::arrange(dplyr::desc(.data$specialty))
}

#' @noRd
test_on_national_totals <- function(estimated, national_totals,
                                    lowest = 0.90, highest = 1.15) {
  estimated |>
    dplyr::summarise(estimated_services = sum(.data$estimated_services),
                     .by = "year") |>
    dplyr::left_join(
      dplyr::select(national_totals, "year", "national_services"),
      by = "year", relationship = "one-to-one"
    ) |>
    dplyr::mutate(
      estimated_over_national = .data$estimated_services /
        .data$national_services,
      is_close = .data$estimated_over_national >= lowest &
        .data$estimated_over_national <= highest
    ) |>
    dplyr::arrange(.data$year)
}

#' @noRd
drop_years_short_of_payments <- function(estimated, most_absent = 0.05,
                                         verbose = TRUE) {
  payment_gaps <- estimated |>
    dplyr::filter(.data$row_kind == "Surgeon", .data$specialty != "Other",
                  .data$is_hidden) |>
    dplyr::summarise(absent = mean(!.data$has_payment), .by = "year")
  log_table(payment_gaps, "Part of the hidden rows without a payment", verbose)
  short_years <- payment_gaps$year[payment_gaps$absent > most_absent]
  if (length(short_years) > 0) {
    log_step("Left out, too few payments: ",
             paste(short_years, collapse = ", "), verbose = verbose)
  }
  dplyr::filter(estimated, !.data$year %in% short_years)
}

#' @noRd
sum_estimates_by_year <- function(estimated) {
  estimated |>
    dplyr::filter(.data$row_kind == "Surgeon", .data$specialty != "Other") |>
    dplyr::summarise(
      services = sum(.data$estimated_services),
      hidden_rows = sum(.data$is_hidden),
      average_hidden = mean(.data$estimated_services[.data$is_hidden]),
      .by = c("year", "specialty")
    ) |>
    dplyr::mutate(specialty = dplyr::if_else(.data$specialty == "Urology",
                                             "urology", "obgyn")) |>
    tidyr::pivot_wider(
      names_from = "specialty", names_glue = "{specialty}_{.value}",
      values_from = c("services", "hidden_rows", "average_hidden")
    ) |>
    dplyr::mutate(urology_pct = 100 * .data$urology_services /
                    (.data$urology_services + .data$obgyn_services)) |>
    dplyr::select("year", "urology_services", "obgyn_services", "urology_pct",
                  "urology_average_hidden", "obgyn_average_hidden",
                  "urology_hidden_rows", "obgyn_hidden_rows") |>
    dplyr::arrange(.data$year)
}

#' @noRd
build_payment_tables <- function(sling_cells, national_totals,
                                 verbose = TRUE) {
  estimated <- estimate_hidden_counts(sling_cells, verbose) |>
    drop_years_short_of_payments(0.05, verbose)
  yearly <- sum_estimates_by_year(estimated)
  shown_test <- test_on_shown_rows(estimated)
  national_test <- test_on_national_totals(estimated, national_totals)
  tested_years <- dplyr::filter(national_test, !is.na(.data$is_close))
  log_table(shown_test, "Test 1, rows that show 11 to 20 slings", verbose)
  log_table(national_test, "Test 2, against the national totals", verbose)
  passed <- c(
    nrow(shown_test) == 2 && all(shown_test$is_close),
    nrow(tested_years) > 0 && all(tested_years$is_close)
  )
  test_rows <- dplyr::bind_rows(
    dplyr::transmute(shown_test, test = "Rows that show 11 to 20 slings",
                     group = .data$specialty,
                     ratio = .data$estimated_over_true, passed = passed[1]),
    dplyr::transmute(national_test, test = "National totals",
                     group = as.character(.data$year),
                     ratio = .data$estimated_over_national, passed = passed[2])
  ) |>
    dplyr::filter(!is.na(.data$ratio))
  has_rule_years <- all(c(2010, 2012, 2015) %in% yearly$year)
  reading_rows <- if (all(passed) && has_rule_years) {
    read_specialty_trend(
      dplyr::transmute(yearly, .data$year, hidden_as = "Estimated",
                       .data$urology_pct), TRUE
    )
  } else {
    tibble::tibble(reading = paste(
      "The payments could not settle the hidden counts, so 1, 5 and 10 stay"
    ))
  }
  old_way <- calculate_urology_share(count_specialty_year(sling_cells),
                                     hidden_row_values, FALSE)
  payment_tables <- list(
    hidden_counts_by_year = yearly, hidden_counts_tests = test_rows,
    hidden_counts_reading = reading_rows, old_way_by_year = old_way
  )
  purrr::iwalk(payment_tables, \(rows, label) log_table(rows, label, verbose))
  payment_tables
}

#' Estimate hidden sling counts in Medicare's national files, 2010 to 2025
#'
#' Runs checks 1 and 2 of HIDDEN_COUNTS_PLAN.md. The files hold no physicians.
#'
#' @param input_paths Named list of paths from `default_input_paths()`.
#' @param step "download" fetches the files one at a time, keeps their sling
#'   rows with the payments, and removes each download. "full" makes the tables.
#' @param specialty_files Tibble with `year` and `url`.
#' @param national_path Table with Medicare's yearly `national_services`.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Named list of tables, also written to `hidden_counts` in
#'   `tables_folder`; `NULL` for "download". Invisibly.
#'
#' @importFrom assertthat assert_that is.flag
#' @importFrom dplyr filter mutate summarise transmute
#' @importFrom purrr iwalk
#' @importFrom readr read_csv
#' @importFrom tidyr pivot_wider
#'
#' @examples
#' \dontrun{
#' addresses <- readr::read_csv("inputs/specialty_payment_addresses.csv")
#' # Example 1: fetch the 16 files, one at a time
#' run_payment_estimates(
#'   input_paths = default_input_paths(), step = "download",
#'   specialty_files = addresses,
#'   national_path = "tables/table_s1_ascertainment_by_year.csv",
#'   verbose = TRUE
#' )
#' # Example 2: every table, with a log (the numbers shown are made up)
#' run_payment_estimates(
#'   input_paths = default_input_paths(), step = "full",
#'   specialty_files = addresses,
#'   national_path = "tables/table_s1_ascertainment_by_year.csv",
#'   verbose = TRUE
#' )$hidden_counts_by_year
#' #>    year urology_services obgyn_services urology_pct
#' #> 1  2010            25000          28000        47.2
#' # Example 3: only the reading, quietly
#' run_payment_estimates(
#'   input_paths = default_input_paths(), step = "full",
#'   specialty_files = addresses,
#'   national_path = "tables/table_s1_ascertainment_by_year.csv",
#'   verbose = FALSE
#' )$hidden_counts_reading
#' }
#' @export
run_payment_estimates <- function(
    input_paths, step = c("download", "full"), specialty_files,
    national_path = "tables/table_s1_ascertainment_by_year.csv",
    verbose = TRUE) {
  step <- match.arg(step)
  assertthat::assert_that(is.list(input_paths), is.data.frame(specialty_files),
                          assertthat::is.flag(verbose),
                          file.exists(national_path))
  log_step("Inputs: step ", step, ", ", nrow(specialty_files), " files, ",
           paste(range(specialty_files$year), collapse = " to "),
           verbose = verbose)
  if (step == "download") {
    download_specialty_slings(
      specialty_files, input_paths, ask_file_size, ask_free_space, 20e9,
      verbose, payment_folder, payment_column
    )
    return(invisible(NULL))
  }
  payment_tables <- gather_specialty_cells(
    input_paths, specialty_files$year, verbose, payment_folder, payment_column
  ) |>
    build_payment_tables(readr::read_csv(national_path, show_col_types = FALSE),
                         verbose)
  purrr::iwalk(payment_tables, function(table_rows, table_name) {
    write_aggregate(table_rows, paste0(table_name, ".csv"),
                    file.path(input_paths$tables_folder, "hidden_counts"),
                    verbose)
  })
  invisible(payment_tables)
}

# ---- Check 3: room for a hidden sling ----

#' @noRd
read_doctor_columns <- function(connection, table_name, wanted_columns,
                                physician_ids, optional_columns = NULL) {
  field_names <- DBI::dbListFields(connection, table_name)
  find_field <- function(column) {
    found <- field_names[tolower(field_names) == tolower(column)]
    if (length(found) == 1) found else NA_character_
  }
  found_fields <- purrr::map_chr(
    purrr::set_names(c(wanted_columns, optional_columns)), find_field
  )
  absent <- wanted_columns[is.na(found_fields[wanted_columns])]
  assertthat::assert_that(
    length(absent) == 0,
    msg = paste0("Stop. ", table_name, " lacks: ",
                 paste(absent, collapse = ", "), ". It has: ",
                 paste(field_names, collapse = ", "))
  )
  assertthat::assert_that(all(stringr::str_detect(physician_ids, "^\\d+$")))
  npi_text <- sprintf("replace(CAST(\"%s\" AS VARCHAR), '.0', '')",
                      pick_npi_column(connection, table_name))
  selected <- purrr::imap_chr(found_fields, function(field, column) {
    if (is.na(field)) sprintf("NULL AS \"%s\"", column) else
      sprintf("CAST(\"%s\" AS VARCHAR) AS \"%s\"", field, column)
  })
  # DISTINCT drops rows that were imported twice
  DBI::dbGetQuery(connection, sprintf(
    "SELECT DISTINCT %s AS \"Rndrng_NPI\", %s FROM \"%s\" WHERE %s IN (%s)",
    npi_text, paste(selected, collapse = ", "), table_name, npi_text,
    paste0("'", physician_ids, "'", collapse = ", ")
  )) |>
    tibble::as_tibble() |>
    dplyr::mutate(dplyr::across(dplyr::everything(), as.character))
}

#' @noRd
read_hidden_totals <- function(connection, physician_ids, years,
                               verbose = TRUE) {
  # by-provider totals hold every service; the by-service rows only the shown
  read_year <- function(data_year) {
    total_columns <- c("Tot_Srvcs", "Tot_Mdcr_Alowd_Amt")
    split_columns <- c("Med_Tot_Srvcs", "Med_Tot_Mdcr_Alowd_Amt")
    totals <- read_doctor_columns(
      connection, find_year_tables(connection, "part_b", data_year)$table_name,
      total_columns, physician_ids, split_columns
    ) |>
      dplyr::mutate(dplyr::across(-"Rndrng_NPI", readr::parse_number))
    check_table(totals, c("Rndrng_NPI", total_columns), "Rndrng_NPI",
                paste(data_year, "provider totals"))
    shown <- read_doctor_columns(
      connection, find_year_tables(connection, "service", data_year)$table_name,
      c("HCPCS_Cd", "HCPCS_Drug_Ind", "Place_Of_Srvc", "Tot_Srvcs",
        "Avg_Mdcr_Alowd_Amt"), physician_ids
    ) |>
      dplyr::mutate(dplyr::across(c("Tot_Srvcs", "Avg_Mdcr_Alowd_Amt"),
                                  readr::parse_number),
                    allowed = .data$Tot_Srvcs * .data$Avg_Mdcr_Alowd_Amt,
                    is_medical = .data$HCPCS_Drug_Ind == "N",
                    is_sling = .data$HCPCS_Cd == "57288")
    check_table(shown, c("Rndrng_NPI", "is_medical", "allowed"),
                c("Rndrng_NPI", "HCPCS_Cd", "Place_Of_Srvc"),
                paste(data_year, "services"))
    shown_sums <- dplyr::summarise(
      shown, shown_services = sum(.data$Tot_Srvcs),
      shown_allowed = sum(.data$allowed),
      shown_medical = sum(.data$Tot_Srvcs[.data$is_medical]),
      shown_medical_allowed = sum(.data$allowed[.data$is_medical]),
      sling_services = sum(.data$Tot_Srvcs[.data$is_sling]),
      sling_allowed = sum(.data$allowed[.data$is_sling]), .by = "Rndrng_NPI"
    )
    log_step(data_year, ": totals for ", nrow(totals), " generalists, ",
             nrow(shown), " shown rows", verbose = verbose)
    totals |>
      dplyr::left_join(shown_sums, by = "Rndrng_NPI",
                       relationship = "one-to-one") |>
      tidyr::replace_na(list(
        shown_services = 0, shown_allowed = 0, shown_medical = 0,
        shown_medical_allowed = 0, sling_services = 0, sling_allowed = 0
      )) |>
      dplyr::transmute(
        .data$Rndrng_NPI, year = data_year, .data$sling_services,
        .data$sling_allowed,
        # Medicare sometimes hides the split into medical and drug services
        has_split = !is.na(.data$Med_Tot_Srvcs) &
          !is.na(.data$Med_Tot_Mdcr_Alowd_Amt),
        hidden_services = dplyr::if_else(
          .data$has_split, .data$Med_Tot_Srvcs - .data$shown_medical,
          .data$Tot_Srvcs - .data$shown_services
        ),
        hidden_allowed = dplyr::if_else(
          .data$has_split,
          .data$Med_Tot_Mdcr_Alowd_Amt - .data$shown_medical_allowed,
          .data$Tot_Mdcr_Alowd_Amt - .data$shown_allowed
        )
      )
  }
  dplyr::bind_rows(purrr::map(years, read_year))
}

#' @noRd
limit_hidden_slings <- function(room_rows) {
  # shown averages are rounded, so a total may fall a little short
  assertthat::assert_that(
    all(room_rows$hidden_services > -1), all(room_rows$hidden_allowed > -25),
    all(room_rows$low_price > 0),
    msg = "Stop. A doctor's total is less than the services shown."
  )
  pmax(0, floor(pmin(room_rows$hidden_services,
                     room_rows$hidden_allowed / room_rows$low_price) + 1e-6))
}

#' @noRd
find_low_prices <- function(sling_rows) {
  # half price is what Medicare pays when a sling is not the main operation
  dplyr::summarise(
    sling_rows,
    low_price = 0.5 * stats::quantile(.data$Avg_Mdcr_Alowd_Amt, 0.05,
                                      names = FALSE), .by = "puf_year"
  ) |>
    dplyr::rename(year = "puf_year")
}

#' @noRd
check_limit_on_known_slings <- function(room_rows, least_right = 0.99,
                                        verbose = TRUE) {
  known_rows <- room_rows |>
    dplyr::filter(.data$sling_services > 0) |>
    dplyr::mutate(
      hidden_services = .data$hidden_services + .data$sling_services,
      hidden_allowed = .data$hidden_allowed + .data$sling_allowed
    )
  assertthat::assert_that(nrow(known_rows) >= 11,
                          msg = "Stop. Too few known slings to test the limit.")
  part_right <- mean(
    limit_hidden_slings(known_rows) >= floor(known_rows$sling_services)
  )
  log_step("Test on generalists with known slings: the limit covers them in ",
           round(100 * part_right, 1), "% of ", nrow(known_rows),
           " doctor-years", verbose = verbose)
  assertthat::assert_that(
    part_right >= least_right,
    msg = "Stop. The limit is too low for doctors whose slings are known."
  )
  100 * part_right
}

#' @noRd
find_highest_limits <- function(room_rows) {
  # the roomier of the two years, so "no room" means neither year had any
  room_rows |>
    dplyr::mutate(limit = limit_hidden_slings(room_rows)) |>
    dplyr::summarise(highest_limit = max(.data$limit), .by = "Rndrng_NPI")
}

#' @noRd
summarise_room <- function(limit_rows, smallest_shown = 11) {
  highest_limit <- limit_rows$highest_limit
  n_all <- length(highest_limit)
  room_counts <- c(sum(highest_limit < 1),
                   sum(highest_limit >= 1 & highest_limit <= 10),
                   sum(highest_limit > 10))
  shown_counts <- if (n_all < smallest_shown) rep("hidden", 3) else
    mask_one_way(room_counts, smallest_shown)
  quarters <- stats::quantile(highest_limit, c(0.5, 0.25, 0.75), names = FALSE)
  tibble::tibble(
    measure = c("No room for a hidden sling in either year",
                "Room for 1 to 10 in a year", "Room for more than 10 in a year",
                "Highest limit in a year, median (IQR)"),
    n = c(shown_counts, hide_small(n_all, smallest_shown)),
    shown = c(
      ifelse(shown_counts == as.character(room_counts),
             sprintf("%d (%.1f)", room_counts, 100 * room_counts / n_all),
             "hidden"),
      if (n_all < smallest_shown) "hidden" else
        sprintf("%s (%s to %s)", format(quarters[1]), format(quarters[2]),
                format(quarters[3]))
    )
  )
}

#' Could generalists who still bill Medicare have hidden slings?
#'
#' Runs check 3 of HIDDEN_COUNTS_PLAN.md: for each generalist who billed in 2022
#' or 2023 without an observed sling, the most slings that the hidden services
#' and the hidden allowed amount leave room for. It is a limit, not an estimate.
#'
#' @param input_paths Named list as in [run_activity_analysis()].
#' @param step "trial" (150 generalists) or "full".
#' @param expected_counts Numbers of generalists, and of generalists with no
#'   Medicare activity in 2022 and 2023, that "full" must find first.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Tibble with `measure`, `n` and `shown`, also written as
#'   `hidden_counts/room_for_hidden_slings.csv` in `tables_folder`. Groups of 1
#'   to 10 doctors are hidden.
#'
#' @importFrom assertthat assert_that is.flag
#' @importFrom DBI dbDisconnect dbGetQuery dbListFields
#' @importFrom dplyr across filter if_else left_join mutate summarise transmute
#' @importFrom purrr imap_chr map map_chr set_names
#' @importFrom readr parse_number
#' @importFrom stats quantile
#'
#' @examples
#' \dontrun{
#' # Example 1: smoke test on 150 generalists
#' run_hidden_room(input_paths = default_input_paths(), step = "trial",
#'                 expected_counts = c(398, 57), verbose = TRUE)
#' # Example 2: everyone (the numbers shown are made up)
#' run_hidden_room(input_paths = default_input_paths(), step = "full",
#'                 expected_counts = c(398, 57), verbose = TRUE)
#' #>   measure                                      n   shown
#' #> 1 No room for a hidden sling in either year    40  40 (17.2)
#' #> 4 Highest limit in a year, median (IQR)       232  60 (4 to 90)
#' # Example 3: everyone, quietly, for one number
#' run_hidden_room(input_paths = default_input_paths(), step = "full",
#'                 expected_counts = c(398, 57), verbose = FALSE)$shown[1]
#' #> [1] "40 (17.2)"
#' }
#' @export
run_hidden_room <- function(input_paths, step = c("trial", "full"),
                            expected_counts = c(398, 57), verbose = TRUE) {
  step <- match.arg(step)
  assertthat::assert_that(assertthat::is.flag(verbose),
                          length(expected_counts) == 2)
  later_years <- 2022:2023
  status_rows <- find_generalist_status(input_paths, step, expected_counts,
                                        verbose) |>
    dplyr::mutate(Rndrng_NPI = as.character(.data$Rndrng_NPI)) |>
    dplyr::filter(.data$practice_status %in% status_levels[1:2])
  low_prices <- read_cached_rows(input_paths$cache, FALSE) |>
    dplyr::filter(.data$puf_year %in% later_years) |>
    find_low_prices()
  log_table(low_prices, "Low price for a sling", verbose)
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  room_rows <- read_hidden_totals(connection, status_rows$Rndrng_NPI,
                                  later_years, verbose) |>
    dplyr::left_join(low_prices, by = "year", relationship = "many-to-one") |>
    dplyr::left_join(
      dplyr::select(status_rows, "Rndrng_NPI", "practice_status"),
      by = "Rndrng_NPI", relationship = "many-to-one"
    )
  check_limit_on_known_slings(
    dplyr::filter(room_rows, .data$practice_status == status_levels[1]),
    verbose = verbose
  )
  still_billing <- room_rows |>
    dplyr::filter(.data$practice_status == status_levels[2])
  assertthat::assert_that(
    all(still_billing$sling_services == 0),
    dplyr::n_distinct(still_billing$Rndrng_NPI) ==
      sum(status_rows$practice_status == status_levels[2]),
    msg = "Stop. The generalists without observed slings don't add up."
  )
  room_table <- summarise_room(find_highest_limits(still_billing))
  write_aggregate(
    room_table, "room_for_hidden_slings.csv",
    file.path(input_paths$tables_folder, "hidden_counts",
              if (step == "trial") "trial" else ""), verbose
  )
  log_table(room_table, "Room for hidden slings", verbose)
}

# ---- The last-year rule on documented retirements ----

#' @noRd
read_confirmed_retirements <- function(retirement_path, years = 2014:2023) {
  # opened at their sources on December 31, 2026. One listed retirement (REI,
  # 2018) is no longer stated on its page, so it is left out
  readr::read_csv(retirement_path, show_col_types = FALSE,
                  col_types = readr::cols(npi = "c")) |>
    dplyr::filter(.data$gold_label == "retired_clinical",
                  .data$retirement_year %in% years,
                  .data$medicare_billing_observed,
                  !(.data$subspecialty == "REI" &
                      .data$retirement_year == 2018)) |>
    dplyr::select(Rndrng_NPI = "npi", "retirement_year")
}

#' @noRd
run_retirement_test <- function(input_paths, retirement_path,
                                expected_doctors = 7, verbose = TRUE) {
  assertthat::assert_that(file.exists(retirement_path))
  retired_rows <- read_confirmed_retirements(retirement_path)
  assertthat::assert_that(
    nrow(retired_rows) == expected_doctors,
    msg = paste0("Stop. Found ", nrow(retired_rows), " confirmed retirements, ",
                 "not ", expected_doctors, ".")
  )
  connection <- open_medicare_database(input_paths$medicare_database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  gap_rows <- read_medicare_activity(connection, retired_rows$Rndrng_NPI,
                                     2013:2023, verbose = FALSE) |>
    find_last_medicare_year() |>
    dplyr::inner_join(retired_rows, by = "Rndrng_NPI",
                      relationship = "one-to-one") |>
    dplyr::mutate(gap = .data$retirement_year - .data$last_year)
  assertthat::assert_that(!anyNA(gap_rows$gap), nrow(gap_rows) > 0)
  gap_table <- tibble::tibble(
    n_doctors = nrow(gap_rows), median_gap = stats::median(gap_rows$gap),
    shortest_gap = min(gap_rows$gap), longest_gap = max(gap_rows$gap)
  )
  write_aggregate(gap_table, "last_year_rule_on_retirements.csv",
                  file.path(input_paths$tables_folder, "hidden_counts"),
                  verbose)
  log_table(gap_table, "Retirement year minus last year in Medicare", verbose)
}
