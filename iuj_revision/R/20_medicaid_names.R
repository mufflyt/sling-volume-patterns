# Names the surgeons behind the Medicaid sling count, for the study lead only.
# The list has names, so it stays in a private folder on the computer.

medicaid_name_columns <- c(
  npi = "NPI", entity = "Entity Type Code",
  organization = "Provider Organization Name (Legal Business Name)",
  last_name = "Provider Last Name (Legal Name)",
  first_name = "Provider First Name",
  city = "Provider Business Practice Location Address City Name",
  state = "Provider Business Practice Location Address State Name"
)

#' @noRd
read_provider_names <- function(nppes_path, wanted_ids, verbose = TRUE) {
  taxonomy_names <- paste0("Healthcare Provider Taxonomy Code_", 1:15)
  assertthat::assert_that(file.exists(nppes_path),
                          msg = paste("NPPES file not found:", nppes_path))
  found_columns <- names(readr::read_csv(nppes_path, n_max = 0,
                                         show_col_types = FALSE))
  stop_on_columns(found_columns, c(medicaid_name_columns, taxonomy_names),
                  "The NPPES file")
  log_step("Reading NPPES in pieces, several minutes: ", nppes_path,
           verbose = verbose)
  wanted_columns <- c(unname(medicaid_name_columns), taxonomy_names)
  provider_rows <- readr::read_csv_chunked(
    nppes_path,
    readr::DataFrameCallback$new(function(piece, position) {
      dplyr::filter(piece, .data$NPI %in% wanted_ids)
    }),
    chunk_size = 200000, progress = FALSE,
    col_types = do.call(readr::cols_only, stats::setNames(
      purrr::map(wanted_columns, function(name) readr::col_character()),
      wanted_columns
    ))
  )
  assertthat::assert_that(!is.null(provider_rows), nrow(provider_rows) > 0,
                          msg = "No provider was found in the NPPES file")
  provider_names <- provider_rows |>
    tidyr::unite("taxonomies", dplyr::all_of(taxonomy_names), sep = " ",
                 na.rm = TRUE) |>
    dplyr::rename(dplyr::all_of(medicaid_name_columns))
  check_table(dplyr::select(provider_names, "npi", "taxonomies"), "npi", "npi",
              "Provider names")
  log_step("NPPES: ", nrow(provider_names), " of ", length(wanted_ids),
           " numbers found", verbose = verbose)
  provider_names
}

#' List the surgeons behind the Medicaid sling count
#'
#' Looks up who the surgeons are in HHS's Medicaid Provider Spending file for
#' slings (code 57288). The definitions are those of [count_medicaid_slings()].
#' The list has names but no provider numbers. It is saved only in
#' `private_folder`, and it is not for the paper or a public repository.
#'
#' @param medicaid_source List with `path`, the Medicaid database, and `table`.
#' @param nppes_path Path to the unzipped `npidata_pfile_*.csv`.
#' @param cohort_volume The paper's cohort, one row a physician and year.
#' @param urogynecologist_ids Provider numbers on either board's list.
#' @param private_folder Folder on this computer for the list.
#' @param known_totals Surgeons and claims already counted. The lookup stops if
#'   it finds other totals.
#' @param verbose `TRUE` logs inputs, steps and the list to the console.
#'
#' @return Tibble, most claims first: `surgeon`, `city`, `state`,
#'   `surgeon_group`, `in_paper`, `first_month`, `last_month`, `n_months`,
#'   `n_claims`, `most_in_a_month` and `billed_by`.
#'
#' @importFrom assertthat assert_that is.string
#' @importFrom DBI dbDisconnect
#' @importFrom dplyr filter summarise left_join transmute arrange desc
#' @importFrom readr read_csv_chunked DataFrameCallback write_csv
#' @importFrom tidyr unite
#'
#' @examples
#' \dontrun{
#' # Example 1: the surgeons of an earlier count
#' medicaid_surgeons <- list_medicaid_surgeons(
#'   medicaid_source = find_medicaid_source(),
#'   nppes_path = "npidata_pfile_20050523-20261213.csv",
#'   cohort_volume = cohort_volume, urogynecologist_ids = board_ids,
#'   private_folder = "work_private", known_totals = c(12, 900),
#'   verbose = TRUE
#' )
#' nrow(medicaid_surgeons)
#' #> [1] 10
#'
#' # Example 2: quietly, then count the states
#' dplyr::count(list_medicaid_surgeons(
#'   medicaid_source = list(path = "medicaid.duckdb", table = "spending"),
#'   nppes_path = "npidata_pfile_20050523-20261213.csv",
#'   cohort_volume = cohort_volume, urogynecologist_ids = board_ids,
#'   private_folder = "work_private", known_totals = c(12, 900),
#'   verbose = FALSE
#' ), state)
#'
#' # Example 3: totals that don't match the count stop the lookup
#' try(list_medicaid_surgeons(
#'   medicaid_source = find_medicaid_source(),
#'   nppes_path = "npidata_pfile_20050523-20261213.csv",
#'   cohort_volume = cohort_volume, urogynecologist_ids = character(),
#'   private_folder = "work_private", known_totals = c(13, 900),
#'   verbose = FALSE
#' ))
#' #> Error : Stop. Found 12 surgeons and 900 claims, not the 13 and 900
#' #>   already reported.
#' }
#' @export
list_medicaid_surgeons <- function(medicaid_source, nppes_path, cohort_volume,
                                   urogynecologist_ids = character(),
                                   private_folder = "work_private",
                                   known_totals,
                                   verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(is.list(medicaid_source),
                          assertthat::is.string(medicaid_source$path),
                          assertthat::is.string(medicaid_source$table),
                          assertthat::is.string(nppes_path),
                          assertthat::is.string(private_folder),
                          is.numeric(known_totals), length(known_totals) == 2,
                          is.character(urogynecologist_ids))
  check_table(cohort_volume, c("Rndrng_NPI", "puf_year", "specialty_group"),
              c("Rndrng_NPI", "puf_year"), "Medicare cohort")
  log_step("Inputs: file ", medicaid_source$path, ", NPPES ", nppes_path,
           ", list to ", private_folder, verbose = verbose)
  connection <- open_medicare_database(medicaid_source$path)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  sling_rows <- read_medicaid_slings(
    connection, medicaid_source$table,
    name_medicaid_columns(connection, medicaid_source$table), "full"
  )
  provider_names <- read_provider_names(nppes_path, unique(stats::na.omit(
    c(sling_rows$servicing_id, sling_rows$billing_id)
  )), verbose)
  surgeon_rows <- type_servicing_ids(
    sling_rows,
    provider_names |>
      dplyr::filter(.data$npi %in% sling_rows$servicing_id) |>
      dplyr::select("npi", "entity", "taxonomies"),
    cohort_volume, urogynecologist_ids, TRUE
  ) |>
    dplyr::filter(.data$servicing_type == "Surgeon") |>
    dplyr::left_join(dplyr::transmute(
      provider_names, billing_id = .data$npi,
      billed_by = dplyr::coalesce(
        .data$organization, paste0(.data$last_name, ", ", .data$first_name)
      )
    ), by = "billing_id", relationship = "many-to-one")
  found_totals <- c(dplyr::n_distinct(surgeon_rows$servicing_id),
                    sum(surgeon_rows$n_claims))
  assertthat::assert_that(
    isTRUE(all.equal(found_totals, as.numeric(known_totals))),
    msg = paste0("Stop. Found ", found_totals[1], " surgeons and ",
                 found_totals[2], " claims, not the ", known_totals[1], " and ",
                 known_totals[2], " already reported.")
  )
  surgeon_list <- surgeon_rows |>
    dplyr::summarise(
      first_month = min(.data$claim_month), last_month = max(.data$claim_month),
      n_months = dplyr::n_distinct(.data$claim_month),
      most_in_a_month = max(.data$n_claims), n_claims = sum(.data$n_claims),
      billed_by = paste(sort(unique(.data$billed_by)), collapse = "; "),
      .by = c("servicing_id", "surgeon_group", "in_paper")
    ) |>
    dplyr::left_join(dplyr::transmute(
      provider_names, servicing_id = .data$npi,
      surgeon = paste0(.data$last_name, ", ", .data$first_name),
      .data$city, .data$state
    ), by = "servicing_id", relationship = "one-to-one") |>
    dplyr::arrange(dplyr::desc(.data$n_claims)) |>
    dplyr::select("surgeon", "city", "state", "surgeon_group", "in_paper",
                  "first_month", "last_month", "n_months", "n_claims",
                  "most_in_a_month", "billed_by")
  dir.create(private_folder, recursive = TRUE, showWarnings = FALSE)
  list_path <- file.path(private_folder, "medicaid_sling_surgeons.csv")
  readr::write_csv(surgeon_list, list_path)
  log_table(surgeon_list, "Surgeons with Medicaid slings", verbose)
  log_step("Wrote ", list_path, ", which has names and stays here",
           verbose = verbose)
  surgeon_list
}
