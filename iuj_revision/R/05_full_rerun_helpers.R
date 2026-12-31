# Helpers for the full rerun. They need the provider-level CMS files, so here
# they are tested only on made-up rows.

#' @noRd
find_puf_file <- function(raw_folder, data_year, verbose = TRUE) {
  # CMS dropped the "MUP_" prefix with the 2024 file
  assertthat::assert_that(dir.exists(raw_folder))
  file_pattern <- sprintf(
    "^(MUP_)?PHY_R\\d{2}_P\\d{2}_V\\d{2}_D%02d_Prov_Svc\\.csv$",
    data_year %% 100
  )
  matching_files <- list.files(raw_folder, file_pattern, full.names = TRUE)
  assertthat::assert_that(
    length(matching_files) == 1,
    msg = paste0("Expected one CMS file for ", data_year, " in ", raw_folder,
                 ", found ", length(matching_files), ".")
  )
  log_step("CMS file for ", data_year, ": ", matching_files, verbose = verbose)
  matching_files
}

#' @noRd
physician_type_pattern <- "Obstetrics|Gynecolog|Urology"

#' @noRd
nonphysician_pattern <- paste0(
  "assistant|nurse|midwi|technician|technologist|therapist|audiologist|",
  "psychologist|social worker|dietitian|counselor|pharmac|ambulatory surgical|",
  "laborator|diagnostic testing|x-ray|immunization|supplier|ambulance"
)

#' @noRd
is_nonphysician <- function(listed_type) {
  stringr::str_detect(
    dplyr::coalesce(listed_type, ""),
    stringr::regex(nonphysician_pattern, ignore_case = TRUE)
  )
}

#' @noRd
drop_nonphysicians <- function(puf_rows) {
  dplyr::filter(puf_rows, .data$Rndrng_Prvdr_Ent_Cd == "I",
                !is_nonphysician(.data$Rndrng_Prvdr_Type))
}

#' @noRd
flag_likely_assistants <- function(puf_rows, max_fee_ratio = 0.25,
                                   verbose = TRUE) {
  # Medicare pays assistants 16% (physicians) or 13.6% (others) of the fee, so
  # rows far below the typical surgeon payment are unlikely to be the surgeon
  check_table(
    puf_rows,
    c("Rndrng_NPI", "Rndrng_Prvdr_Ent_Cd", "Rndrng_Prvdr_Type", "puf_year",
      "Place_Of_Srvc", "Tot_Srvcs", "Avg_Mdcr_Alowd_Amt"),
    c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"), "puf_rows"
  )
  flagged_rows <- puf_rows |>
    dplyr::mutate(
      typical_fee = stats::median(.data$Avg_Mdcr_Alowd_Amt[
        .data$Rndrng_Prvdr_Ent_Cd == "I" &
          stringr::str_detect(.data$Rndrng_Prvdr_Type, physician_type_pattern)
      ]),
      is_likely_assistant = .data$Rndrng_Prvdr_Ent_Cd == "I" &
        .data$Avg_Mdcr_Alowd_Amt < max_fee_ratio * .data$typical_fee,
      .by = c("puf_year", "Place_Of_Srvc")
    )
  assertthat::assert_that(nrow(flagged_rows) == nrow(puf_rows))
  log_step("Likely assistants: ", sum(flagged_rows$is_likely_assistant),
           " of ", nrow(flagged_rows), " rows", verbose = verbose)
  flagged_rows
}

#' @noRd
summarise_biller_types <- function(puf_rows, verbose = TRUE) {
  check_table(
    puf_rows,
    c("Rndrng_NPI", "Rndrng_Prvdr_Ent_Cd", "Rndrng_Prvdr_Type", "puf_year",
      "Place_Of_Srvc", "Tot_Srvcs"),
    c("Rndrng_NPI", "puf_year", "Place_Of_Srvc"), "puf_rows"
  )
  biller_summary <- puf_rows |>
    dplyr::mutate(biller_type = dplyr::case_when(
      .data$Rndrng_Prvdr_Ent_Cd == "O" ~ "Organization",
      stringr::str_detect(.data$Rndrng_Prvdr_Type, physician_type_pattern) ~
        "OB/GYN or urology physician",
      TRUE ~ "Other individual clinician"
    )) |>
    dplyr::summarise(
      n_billers = dplyr::n_distinct(.data$Rndrng_NPI),
      n_services = sum(.data$Tot_Srvcs), .by = "biller_type"
    )
  assertthat::assert_that(
    sum(biller_summary$n_services) == sum(puf_rows$Tot_Srvcs)
  )
  log_table(biller_summary, "Billers by type", verbose)
}
