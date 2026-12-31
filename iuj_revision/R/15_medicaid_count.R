# Counts slings and surgeons in HHS's Medicaid Provider Spending file.
# Group totals only. The definitions are in MEDICAID_COUNT_PLAN.md.

medicaid_columns <- list(
  billing_id = "BILLING_PROVIDER_NPI_NUM",
  servicing_id = "SERVICING_PROVIDER_NPI_NUM",
  procedure_code = "HCPCS_CODE",
  claim_month = c("CLAIM_FROM_MONTH", "CLAIM_MONTH"),
  n_patients = c("TOTAL_PATIENTS", "TOTAL_UNIQUE_BENEFICIARIES"),
  n_claims = c("TOTAL_CLAIM_LINES", "TOTAL_CLAIMS")
)
medicaid_years <- 2018:2024
medicaid_file_rows <- 238015729

#' @noRd
find_one_file <- function(file_patterns, label) {
  found_paths <- unique(Sys.glob(path.expand(file_patterns)))
  assertthat::assert_that(
    length(found_paths) > 0,
    msg = paste(label, "not found at", paste(file_patterns, collapse = ", "))
  )
  assertthat::assert_that(
    length(found_paths) == 1,
    msg = paste0(label, " is in ", length(found_paths), " places: ",
                 paste(found_paths, collapse = ", "))
  )
  found_paths
}

#' @noRd
find_medicaid_source <- function(verbose = TRUE) {
  chosen_path <- Sys.getenv("MEDICAID_DB")
  if (nzchar(chosen_path)) {
    source_path <- find_one_file(chosen_path, "Medicaid file")
    table_name <- Sys.getenv("MEDICAID_TABLE", "spending")
  } else {
    source_path <- find_one_file(paste0(
      "/Volumes/MufflySamsung*/DuckDB/",
      "medicaid_provider_spending_verified.duckdb"
    ), "Medicaid file")
    table_name <- "spending"
  }
  log_step("Medicaid file: ", source_path, ", table ", table_name,
           verbose = verbose)
  list(path = source_path, table = table_name)
}

#' @noRd
name_medicaid_columns <- function(connection, table_name) {
  assertthat::assert_that(
    stringr::str_detect(table_name, "^[A-Za-z0-9_.]+$"),
    msg = paste("Unexpected table name:", table_name)
  )
  field_names <- names(DBI::dbGetQuery(
    connection, paste("SELECT * FROM", table_name, "LIMIT 0")
  ))
  purrr::map_chr(medicaid_columns, function(known_names) {
    found_name <- field_names[toupper(field_names) %in% known_names]
    assertthat::assert_that(
      length(found_name) == 1,
      msg = paste("No single column for", paste(known_names, collapse = " or "),
                  "among", paste(field_names, collapse = ", "))
    )
    found_name
  })
}

#' @noRd
number_sql <- function(connection, column_name) {
  # text that is not a number becomes missing, never zero
  if (inherits(connection, "SQLiteConnection")) {
    return(sprintf(
      "CASE WHEN \"%s\" GLOB '[0-9]*' THEN CAST(\"%s\" AS DOUBLE) END",
      column_name, column_name
    ))
  }
  sprintf("TRY_CAST(\"%s\" AS DOUBLE)", column_name)
}

#' @noRd
check_whole_file <- function(connection, table_name, column_names, step) {
  month_text <- sprintf("substr(CAST(\"%s\" AS VARCHAR), 1, 7)",
                        column_names[["claim_month"]])
  where_text <- if (step == "trial") {
    paste("WHERE", month_text, "LIKE '2018%'")
  } else {
    ""
  }
  DBI::dbGetQuery(connection, paste(
    "SELECT COUNT(*) AS n_rows, MIN(claims) AS smallest_claims,",
    "MIN(patients) AS smallest_patients,",
    "SUM(CASE WHEN claims < 12 THEN 1 ELSE 0 END) AS rows_under_12_claims,",
    "SUM(CASE WHEN patients < 12 THEN 1 ELSE 0 END)",
    "AS rows_under_12_patients,",
    "SUM(CASE WHEN claims < 12 AND patients < 12 THEN 1 ELSE 0 END)",
    "AS rows_under_12_both,",
    "SUM(CASE WHEN claims IS NULL OR patients IS NULL THEN 1 ELSE 0 END)",
    "AS rows_without_a_number, MIN(claim_month) AS first_month,",
    "MAX(claim_month) AS last_month,",
    "COUNT(DISTINCT claim_month) AS n_months FROM (SELECT",
    number_sql(connection, column_names[["n_claims"]]), "AS claims,",
    number_sql(connection, column_names[["n_patients"]]), "AS patients,",
    month_text, "AS claim_month FROM", table_name, where_text, ") checked"
  )) |>
    tibble::as_tibble() |>
    dplyr::mutate(rows_checked = "Whole file", .before = 1) |>
    dplyr::mutate(dplyr::across(dplyr::starts_with("rows_under") |
                                  dplyr::matches("^n_|^smallest|without"),
                                as.numeric))
}

#' @noRd
clean_id <- function(id_text) {
  dplyr::na_if(stringr::str_remove(stringr::str_trim(id_text), "\\.0$"), "")
}

#' @noRd
read_medicaid_slings <- function(connection, table_name, column_names, step) {
  selected <- paste(sprintf("CAST(\"%s\" AS VARCHAR) AS %s", column_names,
                            names(column_names)), collapse = ", ")
  sling_rows <- DBI::dbGetQuery(connection, sprintf(
    "SELECT %s FROM %s WHERE trim(CAST(\"%s\" AS VARCHAR)) = '57288'",
    selected, table_name, column_names[["procedure_code"]]
  )) |>
    tibble::as_tibble() |>
    dplyr::mutate(
      dplyr::across(c("billing_id", "servicing_id"), clean_id),
      dplyr::across(c("n_patients", "n_claims"), function(number_text) {
        suppressWarnings(as.numeric(number_text))
      }),
      claim_month = stringr::str_sub(.data$claim_month, 1, 7),
      year = as.integer(stringr::str_sub(.data$claim_month, 1, 4))
    ) |>
    dplyr::select(-"procedure_code")
  if (step == "trial") {
    sling_rows <- dplyr::filter(sling_rows, .data$year == 2018)
  }
  assertthat::assert_that(
    all(sling_rows$year %in% medicaid_years),
    msg = "A sling row has a month outside 2018 to 2024"
  )
  assertthat::assert_that(
    anyDuplicated(sling_rows) == 0,
    msg = "Sling rows are repeated, so claims would count twice"
  )
  sling_rows
}

#' @noRd
check_sling_rows <- function(sling_rows) {
  smallest <- function(numbers) {
    if (all(is.na(numbers))) NA_real_ else min(numbers, na.rm = TRUE)
  }
  dplyr::summarise(
    sling_rows, rows_checked = "Slings (57288)", n_rows = dplyr::n(),
    smallest_claims = smallest(.data$n_claims),
    smallest_patients = smallest(.data$n_patients),
    rows_under_12_claims = sum(.data$n_claims < 12, na.rm = TRUE),
    rows_under_12_patients = sum(.data$n_patients < 12, na.rm = TRUE),
    rows_under_12_both = sum(.data$n_claims < 12 & .data$n_patients < 12,
                             na.rm = TRUE),
    rows_without_a_number = sum(is.na(.data$n_claims) |
                                  is.na(.data$n_patients)),
    first_month = dplyr::first(sort(.data$claim_month)),
    last_month = dplyr::last(sort(.data$claim_month)),
    n_months = dplyr::n_distinct(.data$claim_month)
  )
}

#' @noRd
read_nppes_types <- function(nppes_path, wanted_ids, verbose = TRUE) {
  empty_types <- tibble::tibble(npi = character(), entity = character(),
                                taxonomies = character())
  if (is.na(nppes_path) || length(wanted_ids) == 0) {
    log_step("NPPES not read", verbose = verbose)
    return(empty_types)
  }
  assertthat::assert_that(file.exists(nppes_path),
                          msg = paste("NPPES file not found:", nppes_path))
  log_step("Reading NPPES in pieces, several minutes: ", nppes_path,
           verbose = verbose)
  taxonomy_names <- paste0("Healthcare Provider Taxonomy Code_", 1:15)
  wanted_names <- c("NPI", "Entity Type Code", taxonomy_names)
  absent_names <- setdiff(wanted_names, names(readr::read_csv(
    nppes_path, n_max = 0, show_col_types = FALSE
  )))
  assertthat::assert_that(
    length(absent_names) == 0,
    msg = paste("NPPES file lacks", paste(absent_names, collapse = ", "))
  )
  keep_wanted <- function(piece, position) {
    dplyr::filter(piece, .data$NPI %in% wanted_ids)
  }
  nppes_types <- readr::read_csv_chunked(
    nppes_path, readr::DataFrameCallback$new(keep_wanted),
    chunk_size = 200000, progress = FALSE,
    col_types = do.call(readr::cols_only, stats::setNames(
      purrr::map(wanted_names, function(name) readr::col_character()),
      wanted_names
    ))
  )
  if (is.null(nppes_types) || nrow(nppes_types) == 0) return(empty_types)
  nppes_types <- nppes_types |>
    tidyr::unite("taxonomies", dplyr::all_of(taxonomy_names), sep = " ",
                 na.rm = TRUE) |>
    dplyr::transmute(npi = .data$NPI, entity = .data$`Entity Type Code`,
                     .data$taxonomies)
  check_table(nppes_types, "npi", "npi", "NPPES rows")
  log_step("NPPES: ", nrow(nppes_types), " of ", length(wanted_ids),
           " servicing numbers found", verbose = verbose)
  nppes_types
}

#' @noRd
type_servicing_ids <- function(sling_rows, nppes_types, cohort_volume,
                               urogynecologist_ids, nppes_was_read) {
  paper_groups <- cohort_volume |>
    dplyr::slice_max(.data$puf_year, n = 1, by = "Rndrng_NPI",
                     with_ties = FALSE) |>
    dplyr::transmute(npi = as.character(.data$Rndrng_NPI),
                     paper_group = as.character(.data$specialty_group))
  has_taxonomy <- function(taxonomies, pattern) {
    dplyr::coalesce(stringr::str_detect(taxonomies, pattern), FALSE)
  }
  typed_ids <- tibble::tibble(npi = unique(sling_rows$servicing_id)) |>
    dplyr::left_join(nppes_types, by = "npi",
                     relationship = "one-to-one", na_matches = "never") |>
    dplyr::left_join(paper_groups, by = "npi",
                     relationship = "one-to-one", na_matches = "never") |>
    dplyr::mutate(
      in_paper = !is.na(.data$paper_group),
      on_roster = !is.na(.data$npi) & .data$npi %in% urogynecologist_ids,
      surgeon_group = dplyr::case_when(
        .data$in_paper ~ .data$paper_group,
        .data$on_roster ~ "Certified urogynecologist",
        !.data$entity %in% "1" ~ NA_character_,
        has_taxonomy(.data$taxonomies, "\\b2088") ~ "Urologist",
        has_taxonomy(.data$taxonomies, "\\b207V") ~ "OB/GYN"
      ),
      servicing_type = dplyr::case_when(
        is.na(.data$npi) ~ "No servicing number",
        !is.na(.data$surgeon_group) ~ "Surgeon",
        !nppes_was_read ~ "Not looked up",
        is.na(.data$entity) ~ "Not in NPPES",
        .data$entity == "2" &
          has_taxonomy(.data$taxonomies, "\\b261QA1903") ~ "Surgery center",
        .data$entity == "2" &
          has_taxonomy(.data$taxonomies, "\\b28[1-6]") ~ "Hospital",
        .data$entity == "2" ~ "Other organization",
        has_taxonomy(.data$taxonomies,
                     "\\b(363|364S|367|163W)") ~ "Assistant or nurse",
        TRUE ~ "Other person"
      )
    )
  dplyr::left_join(
    sling_rows,
    dplyr::select(typed_ids, "npi", "in_paper", "surgeon_group",
                  "servicing_type"),
    by = c("servicing_id" = "npi"), relationship = "many-to-one"
  )
}

person_types <- c("Surgeon", "Assistant or nurse", "Other person")
organization_types <- c("Surgery center", "Hospital", "Other organization")

#' @noRd
count_ids <- function(id_values, keep = TRUE) {
  dplyr::n_distinct(id_values[keep], na.rm = TRUE)
}

#' @noRd
count_medicaid_years <- function(typed_rows, cohort_volume, years) {
  paper_years <- cohort_volume |>
    dplyr::summarise(
      paper_surgeons_in_medicare = count_ids(.data$Rndrng_NPI),
      .by = "puf_year"
    )
  typed_rows |>
    dplyr::mutate(is_surgeon = .data$servicing_type == "Surgeon") |>
    dplyr::summarise(
      # before n_claims is replaced by its yearly total
      surgeon_claims = sum(.data$n_claims[.data$is_surgeon], na.rm = TRUE),
      n_rows = dplyr::n(), n_claims = sum(.data$n_claims, na.rm = TRUE),
      n_servicing_npis = count_ids(.data$servicing_id),
      n_billing_npis = count_ids(.data$billing_id),
      n_people = count_ids(.data$servicing_id,
                           .data$servicing_type %in% person_types),
      n_organizations = count_ids(
        .data$servicing_id, .data$servicing_type %in% organization_types
      ),
      n_surgeons = count_ids(.data$servicing_id, .data$is_surgeon),
      paper_surgeons_in_medicaid = count_ids(.data$servicing_id,
                                             .data$in_paper),
      .by = "year"
    ) |>
    tidyr::complete(year = years) |>
    dplyr::mutate(dplyr::across(-"year", function(counted) {
      dplyr::coalesce(as.numeric(counted), 0)
    })) |>
    dplyr::left_join(paper_years, by = c("year" = "puf_year")) |>
    dplyr::arrange(.data$year)
}

#' @noRd
count_surgeon_groups <- function(typed_rows) {
  typed_rows |>
    dplyr::filter(.data$servicing_type == "Surgeon") |>
    dplyr::summarise(
      n_surgeons = count_ids(.data$servicing_id),
      n_claims = sum(.data$n_claims, na.rm = TRUE),
      .by = c("in_paper", "surgeon_group")
    ) |>
    dplyr::arrange(dplyr::desc(.data$in_paper), .data$surgeon_group)
}

#' @noRd
count_servicing_types <- function(typed_rows) {
  typed_rows |>
    dplyr::summarise(
      n_npis = count_ids(.data$servicing_id), n_rows = dplyr::n(),
      n_claims = sum(.data$n_claims, na.rm = TRUE), .by = "servicing_type"
    ) |>
    dplyr::arrange(dplyr::desc(.data$n_claims))
}

#' @noRd
find_double_counting <- function(typed_rows) {
  # same billing number and month: could one operation be there twice?
  typed_rows |>
    dplyr::summarise(
      has_surgeon = any(.data$servicing_type == "Surgeon"),
      has_organization = any(.data$servicing_type %in% organization_types),
      has_other_person = any(.data$servicing_type %in%
                               setdiff(person_types, "Surgeon")),
      n_claims_here = sum(.data$n_claims, na.rm = TRUE),
      surgeon_claims_here = sum(
        .data$n_claims[.data$servicing_type == "Surgeon"], na.rm = TRUE
      ),
      .by = c("billing_id", "claim_month")
    ) |>
    dplyr::summarise(
      n_billing_months = dplyr::n(), n_claims = sum(.data$n_claims_here),
      surgeon_claims = sum(.data$surgeon_claims_here),
      .by = c("has_surgeon", "has_organization", "has_other_person")
    ) |>
    dplyr::arrange(dplyr::desc(.data$n_claims))
}

#' @noRd
judge_medicaid_count <- function(yearly, n_surgeons_total,
                                 min_total = 100, min_yearly = 30) {
  tibble::tibble(
    n_surgeons_total = n_surgeons_total,
    fewest_surgeons_in_a_year = min(yearly$n_surgeons),
    rule = paste("At least", min_total, "surgeons in all and", min_yearly,
                 "in every year"),
    is_enough = n_surgeons_total >= min_total &&
      min(yearly$n_surgeons) >= min_yearly
  )
}

#' Count slings and surgeons in the Medicaid spending file
#'
#' Opens HHS's Medicaid Provider Spending file read-only and counts code 57288
#' by year: rows, claims, people, organizations and surgeons. Shows how many
#' surgeons are already in the Medicare cohort, whether facilities or
#' assistants appear beside them, and how small the smallest rows are. Writes
#' group totals only; it refuses to write a provider number.
#'
#' Patients are counted by month in this file, so they are never added up.
#'
#' @param medicaid_source List with `path` (DuckDB file, or SQLite for tests)
#'   and `table`.
#' @param nppes_path Path to NPPES's `npidata_pfile` CSV, which tells people
#'   from organizations. `NA` skips it; then only surgeons in the cohort or on
#'   a roster are recognized.
#' @param cohort_volume Data frame of the Medicare cohort with `Rndrng_NPI`,
#'   `puf_year`, `specialty_group`.
#' @param urogynecologist_ids Character vector of certified urogynecologists'
#'   provider numbers.
#' @param tables_folder Folder for the CSV files.
#' @param step "check" (columns and row total only), "trial" (2018 only) or
#'   "full".
#' @param expected_rows Rows the complete file has. "check" and "full" stop if
#'   the number differs.
#' @param verbose Logical. Log inputs, steps, tables and file paths?
#'
#' @return Named list of tibbles, each also written as a CSV: `file_checks`,
#'   `yearly`, `surgeon_groups`, `servicing_types`, `double_counting` and
#'   `reading`. For "check", a one-row tibble.
#'
#' @importFrom assertthat assert_that
#' @importFrom DBI dbGetQuery dbDisconnect
#' @importFrom dplyr filter mutate summarise left_join
#' @importFrom purrr iwalk map map_chr
#' @importFrom readr read_csv_chunked
#' @importFrom stringr str_detect str_sub
#' @importFrom tidyr complete unite
#'
#' @examples
#' \dontrun{
#' cohort_volume <- tibble::tibble(
#'   Rndrng_NPI = "1000000011", puf_year = 2018L,
#'   specialty_group = "General OB/GYN"
#' )
#'
#' # Example 1: is the file whole, and does it have the columns?
#' count_medicaid_slings(
#'   medicaid_source = list(path = "spending.duckdb", table = "spending"),
#'   nppes_path = "npidata_pfile.csv", cohort_volume = cohort_volume,
#'   urogynecologist_ids = "1000000033", tables_folder = "medicaid",
#'   step = "check", expected_rows = 238015729, verbose = TRUE
#' )
#' #> # A tibble: 1 x 2
#' #>      n_rows table_name
#' #>       <dbl> <chr>
#' #> 1 238015729 spending
#'
#' # Example 2: 2018 only, quietly, without NPPES
#' trial_counts <- count_medicaid_slings(
#'   medicaid_source = list(path = "spending.duckdb", table = "spending"),
#'   nppes_path = NA_character_, cohort_volume = cohort_volume,
#'   urogynecologist_ids = "1000000033", tables_folder = "medicaid_trial",
#'   step = "trial", expected_rows = 238015729, verbose = FALSE
#' )
#' trial_counts$yearly[, c("year", "n_claims", "n_surgeons")]
#' #>    year n_claims n_surgeons
#' #> 1  2018       54          1
#'
#' # Example 3: every year, from a table inside a larger database
#' full_counts <- count_medicaid_slings(
#'   medicaid_source = list(
#'     path = "warehouse.duckdb",
#'     table = "hhs_open_data.medicaid_provider_spending"
#'   ),
#'   nppes_path = "npidata_pfile.csv", cohort_volume = cohort_volume,
#'   urogynecologist_ids = c("1000000011", "1000000033"),
#'   tables_folder = "medicaid", step = "full",
#'   expected_rows = 238015729, verbose = TRUE
#' )
#' full_counts$reading
#' #>   n_surgeons_total fewest_surgeons_in_a_year is_enough
#' #> 1                3                         0 FALSE
#' }
#' @export
count_medicaid_slings <- function(medicaid_source, nppes_path = NA_character_,
                                  cohort_volume,
                                  urogynecologist_ids = character(),
                                  tables_folder = "tables_2024/medicaid",
                                  step = c("check", "trial", "full"),
                                  expected_rows = medicaid_file_rows,
                                  verbose = TRUE) {
  step <- match.arg(step)
  check_verbose(verbose)
  assertthat::assert_that(is.list(medicaid_source),
                          assertthat::is.string(medicaid_source$path),
                          assertthat::is.string(medicaid_source$table))
  assertthat::assert_that(is.character(urogynecologist_ids),
                          assertthat::is.number(expected_rows))
  check_table(cohort_volume, c("Rndrng_NPI", "puf_year", "specialty_group"),
              c("Rndrng_NPI", "puf_year"), "Medicare cohort")
  log_step("Inputs: file ", medicaid_source$path, ", table ",
           medicaid_source$table, ", NPPES ", nppes_path, ", step ", step,
           ", cohort of ", count_ids(cohort_volume$Rndrng_NPI),
           " physicians, tables to ", tables_folder, verbose = verbose)
  connection <- open_medicare_database(medicaid_source$path)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  column_names <- name_medicaid_columns(connection, medicaid_source$table)
  log_step("Columns used: ", paste(column_names, collapse = ", "),
           verbose = verbose)
  n_file_rows <- as.numeric(DBI::dbGetQuery(connection, paste(
    "SELECT COUNT(*) AS n_rows FROM", medicaid_source$table
  ))$n_rows)
  log_step("Rows in the file: ", n_file_rows, verbose = verbose)
  assertthat::assert_that(
    step == "trial" || n_file_rows == expected_rows,
    msg = paste0("The file has ", n_file_rows, " rows, not ", expected_rows,
                 ". It may be cut off or another release.")
  )
  if (step == "check") {
    assertthat::assert_that(is.na(nppes_path) || file.exists(nppes_path),
                            msg = paste("NPPES file not found:", nppes_path))
    return(tibble::tibble(n_rows = n_file_rows,
                          table_name = medicaid_source$table))
  }

  sling_rows <- read_medicaid_slings(connection, medicaid_source$table,
                                     column_names, step)
  log_step("Slings: ", nrow(sling_rows), " rows, ",
           sum(sling_rows$n_claims, na.rm = TRUE), " claims",
           verbose = verbose)
  n_repeated_keys <- sum(duplicated(dplyr::select(
    sling_rows, "billing_id", "servicing_id", "claim_month"
  )))
  log_step("Rows sharing provider pair and month, different amounts: ",
           n_repeated_keys, verbose = verbose)
  servicing_ids <- unique(stats::na.omit(sling_rows$servicing_id))
  nppes_types <- read_nppes_types(nppes_path, servicing_ids, verbose)
  typed_rows <- type_servicing_ids(sling_rows, nppes_types, cohort_volume,
                                   urogynecologist_ids, !is.na(nppes_path))
  assertthat::assert_that(nrow(typed_rows) == nrow(sling_rows),
                          msg = "Matching providers changed the row count")

  yearly <- count_medicaid_years(
    typed_rows, cohort_volume, if (step == "trial") 2018L else medicaid_years
  )
  surgeon_groups <- count_surgeon_groups(typed_rows)
  sling_counts <- list(
    file_checks = dplyr::bind_rows(
      check_whole_file(connection, medicaid_source$table, column_names, step),
      check_sling_rows(sling_rows)
    ),
    yearly = yearly,
    surgeon_groups = surgeon_groups,
    servicing_types = count_servicing_types(typed_rows),
    double_counting = find_double_counting(typed_rows),
    reading = judge_medicaid_count(yearly, sum(surgeon_groups$n_surgeons))
  )
  # every claim must land once in each table
  n_claims_read <- sum(sling_rows$n_claims, na.rm = TRUE)
  purrr::walk(sling_counts[c("yearly", "servicing_types", "double_counting")],
              function(counted) {
                assertthat::assert_that(
                  isTRUE(all.equal(sum(counted$n_claims), n_claims_read)),
                  msg = "A table lost or repeated claims"
                )
              })
  purrr::iwalk(sling_counts, function(counted, table_label) {
    log_table(counted, table_label, verbose)
    write_aggregate(counted, paste0("medicaid_", table_label, ".csv"),
                    tables_folder, verbose)
  })
  log_step("Finished ", step, verbose = verbose)
  sling_counts
}
