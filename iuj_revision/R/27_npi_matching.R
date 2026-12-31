# Links sling surgeons to the OB/GYN board's list by name and other clues,
# following NPI_MATCHING_PLAN.md. The surgeon's NPI is known, so the question
# is which person on the list the surgeon is. Names stay on this computer.

obgyn_groups <- c("URPS (OB/GYN)", "MIGS", "General OB/GYN")
board_list_columns <- c("abog_id", "first", "middle", "last", "suffix",
                        "honorific", "city", "state", "startdate",
                        "sub1startdate", "subspecialty", "npi")
outcome_columns <- c("tot_srvcs", "tot_benes", "annual_sling_count",
                     "n_services", "n_patients", "specialty_group",
                     "surgeon_group", "hcpcs_cd", "slings", "subspecialty",
                     "is_urogynecologist", "rndrng_prvdr_type",
                     "taxonomy_code")

# points from the plan: how much a clue favors the same person. State and city
# are one clue, because people in one state often share the city too
match_points <- c(
  only_name = 5, variant_name = 2, same_city = 2.2, same_state = 1,
  place_differs = -2.8, graduation_fits = 1, graduation_long = -3.9,
  graduation_short = -3.6, npi_year_off = -2.7, degree_agrees = 0.1,
  degree_differs = -6.5, middle_agrees = 2.9, initial_agrees = 2.2,
  initial_differs = -4.2, suffix_differs = -4.2
)
match_rule <- c(needed_points = 6.6, needed_lead = 6.6, dropped_below = 0)

# ---- Names and degrees ----

#' @noRd
tidy_words <- function(name_text) {
  # keeps the words apart, without accents, degrees or Jr. and III
  plain_words <- stringi::stri_trans_general(name_text, "Latin-ASCII") |>
    stringr::str_to_upper() |>
    stringr::str_remove(",.*$") |>
    stringr::str_remove_all("['.`]") |>
    stringr::str_replace_all("[^A-Z]+", " ") |>
    stringr::str_squish()
  # only after another word, because Ma, Do and Senior are also surnames
  trimmed_words <- plain_words |>
    stringr::str_remove("(?<=[A-Z] )(MD|JR|SR|II|III|IV)$") |>
    stringr::str_squish()
  dplyr::na_if(trimmed_words, "")
}

#' @noRd
clean_name <- function(name_text) {
  stringr::str_remove_all(tidy_words(name_text), " ")
}

#' @noRd
read_suffix <- function(name_text) {
  found_suffix <- stringr::str_to_upper(name_text) |>
    stringr::str_remove_all("\\.") |>
    stringr::str_extract("(^|[ ,])(JR|JUNIOR|SR|II|III|IV)\\s*$") |>
    stringr::str_remove_all("[ ,]")
  dplyr::recode(found_suffix, JUNIOR = "JR")
}

#' @noRd
read_degree <- function(degree_text) {
  plain_text <- stringr::str_to_upper(degree_text) |>
    stringr::str_remove_all("\\.") |>
    stringr::str_replace_all("[^A-Z]+", " ") |>
    stringr::str_replace_all("\\bM D\\b", "MD") |>
    stringr::str_replace_all("\\bD O\\b", "DO")
  is_md <- stringr::str_detect(plain_text, "\\b(MD|MBBS|MBCHB|MBBCH|MBCH)\\b")
  is_do <- stringr::str_detect(plain_text, "\\bDO\\b")
  dplyr::case_when(is_md & is_do ~ NA_character_, is_md ~ "MD", is_do ~ "DO",
                   TRUE ~ NA_character_)
}

#' @noRd
only_value <- function(values) {
  # a fact that two sources give differently is treated as unknown
  known_values <- unique(values[!is.na(values)])
  if (length(known_values) == 1) known_values else values[NA_integer_][1]
}

# ---- The board's list ----

#' @noRd
clean_board_list <- function(roster_rows, verbose = TRUE) {
  assertthat::assert_that(is.data.frame(roster_rows))
  stop_on_columns(names(roster_rows), board_list_columns, "The board's list")
  check_table(dplyr::select(roster_rows, "abog_id"), "abog_id", "abog_id",
              "The board's list")
  board_list <- roster_rows |>
    dplyr::transmute(
      board_id = as.character(.data$abog_id),
      board_name = stringr::str_squish(paste(
        .data$first, dplyr::coalesce(.data$middle, ""), .data$last,
        dplyr::coalesce(.data$suffix, "")
      )),
      first_key = clean_name(.data$first), middle_key = clean_name(.data$middle),
      last_key = clean_name(.data$last), last_words = tidy_words(.data$last),
      board_suffix = dplyr::coalesce(read_suffix(.data$suffix),
                                     read_suffix(.data$last)),
      board_degree = read_degree(.data$honorific),
      board_city = clean_name(.data$city),
      board_state = stringr::str_to_upper(.data$state),
      certified_year = as.integer(stringr::str_extract(.data$startdate,
                                                       "^\\d{4}")),
      # 1900 is the list's code for "no date". On or after the subspecialty
      # date, it can't be the general certification that everyone is judged by
      certified_year = dplyr::if_else(
        .data$certified_year == 1900L |
          dplyr::coalesce(.data$startdate >= .data$sub1startdate, FALSE),
        NA_integer_, .data$certified_year
      ),
      is_urogynecologist = stringr::str_detect(
        dplyr::coalesce(.data$subspecialty, ""),
        stringr::regex("female pelvic medicine|reconstructive", TRUE)
      ),
      certified_text = .data$startdate, old_npi = .data$npi
    ) |>
    dplyr::filter(!is.na(.data$first_key), !is.na(.data$last_key)) |>
    # one person only if everything we have is known and the same
    dplyr::mutate(person_key = ifelse(
      is.na(.data$certified_text) | is.na(.data$board_city) |
        is.na(.data$board_state) |
        dplyr::coalesce(nchar(.data$middle_key), 0L) < 2,
      .data$board_id,
      paste(.data$first_key, .data$middle_key, .data$last_key,
            .data$board_suffix, .data$certified_text, .data$board_city,
            .data$board_state)
    )) |>
    dplyr::mutate(is_urogynecologist = any(.data$is_urogynecologist),
                  old_npi = dplyr::first(stats::na.omit(.data$old_npi)),
                  .by = "person_key") |>
    dplyr::distinct(.data$person_key, .keep_all = TRUE) |>
    dplyr::select(-"person_key", -"certified_text") |>
    dplyr::add_count(.data$first_key, .data$last_key, name = "n_same_name")
  log_step("The board's list: ", nrow(roster_rows), " entries, ",
           nrow(board_list), " people, ", sum(board_list$is_urogynecologist),
           " certified in urogynecology", verbose = verbose)
  board_list
}

# ---- What is known about the surgeons ----

#' @noRd
registry_columns <- c(
  npi = "NPI", last_name = "Provider Last Name (Legal Name)",
  first_name = "Provider First Name", middle_name = "Provider Middle Name",
  suffix_text = "Provider Name Suffix Text",
  degree_text = "Provider Credential Text",
  other_last = "Provider Other Last Name",
  other_first = "Provider Other First Name",
  other_middle = "Provider Other Middle Name",
  issued = "Provider Enumeration Date",
  practice_city = "Provider Business Practice Location Address City Name",
  practice_state = "Provider Business Practice Location Address State Name",
  mailing_city = "Provider Business Mailing Address City Name",
  mailing_state = "Provider Business Mailing Address State Name"
)

#' @noRd
read_registry_clues <- function(nppes_path, surgeon_ids, verbose = TRUE) {
  assertthat::assert_that(file.exists(nppes_path),
                          msg = paste("NPPES file not found:", nppes_path))
  licence_columns <- paste0("Provider License Number State Code_", 1:15)
  specialty_columns <- paste0("Healthcare Provider Taxonomy Code_", 1:15)
  wanted_columns <- c(unname(registry_columns), licence_columns,
                      specialty_columns)
  found_columns <- names(readr::read_csv(nppes_path, n_max = 0,
                                         show_col_types = FALSE))
  stop_on_columns(found_columns, wanted_columns, "The NPPES file")
  log_step("Reading NPPES in pieces, several minutes: ", nppes_path,
           verbose = verbose)
  registry_rows <- readr::read_csv_chunked(
    nppes_path,
    readr::DataFrameCallback$new(function(piece, position) {
      dplyr::filter(piece, .data$NPI %in% surgeon_ids)
    }),
    chunk_size = 200000, progress = FALSE,
    col_types = do.call(readr::cols_only, stats::setNames(
      purrr::map(wanted_columns, function(name) readr::col_character()),
      wanted_columns
    ))
  ) |>
    dplyr::rename(dplyr::all_of(registry_columns))
  check_table(dplyr::select(registry_rows, "npi"), "npi", "npi",
              "Registry rows")
  log_step("NPPES: ", nrow(registry_rows), " of ", length(surgeon_ids),
           " surgeons found", verbose = verbose)
  list(
    names = dplyr::bind_rows(
      dplyr::transmute(registry_rows, .data$npi, .data$first_name,
                       .data$middle_name, .data$last_name, is_former = FALSE),
      dplyr::transmute(
        registry_rows, .data$npi,
        first_name = dplyr::coalesce(.data$other_first, .data$first_name),
        middle_name = .data$other_middle, last_name = .data$other_last,
        is_former = TRUE
      )
    ) |>
      dplyr::filter(!is.na(.data$last_name)),
    places = dplyr::bind_rows(
      dplyr::transmute(registry_rows, .data$npi, city = .data$practice_city,
                       state = .data$practice_state),
      dplyr::transmute(registry_rows, .data$npi, city = .data$mailing_city,
                       state = .data$mailing_state),
      registry_rows |>
        dplyr::select("npi", dplyr::all_of(licence_columns)) |>
        tidyr::pivot_longer(-"npi", names_to = NULL, values_to = "state") |>
        dplyr::mutate(city = NA_character_)
    ) |>
      dplyr::filter(!is.na(.data$state)) |>
      dplyr::distinct(),
    facts = dplyr::transmute(
      registry_rows, .data$npi, degree = read_degree(.data$degree_text),
      name_suffix = dplyr::coalesce(read_suffix(.data$suffix_text),
                                    read_suffix(.data$last_name)),
      npi_year = as.integer(stringr::str_extract(.data$issued, "\\d{4}"))
    ) |>
      dplyr::arrange(.data$npi),
    # looked at only after the match, never as a clue
    specialties = registry_rows |>
      dplyr::select("npi", dplyr::all_of(specialty_columns)) |>
      tidyr::pivot_longer(-"npi", names_to = NULL,
                          values_to = "taxonomy_code") |>
      dplyr::filter(!is.na(.data$taxonomy_code)) |>
      dplyr::distinct()
  )
}

#' @noRd
billing_columns <- c(
  npi = "Rndrng_NPI", last_name = "Rndrng_Prvdr_Last_Org_Name",
  first_name = "Rndrng_Prvdr_First_Name", middle_name = "Rndrng_Prvdr_MI",
  degree_text = "Rndrng_Prvdr_Crdntls", city = "Rndrng_Prvdr_City",
  state = "Rndrng_Prvdr_State_Abrvtn"
)

#' @noRd
read_billing_clues <- function(connection, surgeon_ids, years,
                               verbose = TRUE) {
  # names change with marriage and places with a move, so every year is read
  billing_rows <- find_year_tables(connection, "service", years) |>
    purrr::pmap(function(table_name, year) {
      stop_on_columns(DBI::dbListFields(connection, table_name),
                      billing_columns, table_name)
      DBI::dbGetQuery(connection, sprintf(
        "SELECT DISTINCT %s FROM \"%s\" WHERE CAST(\"Rndrng_NPI\" AS VARCHAR) IN (%s)",
        paste0("CAST(\"", billing_columns, "\" AS VARCHAR) AS \"",
               names(billing_columns), "\"", collapse = ", "),
        table_name, paste0("'", surgeon_ids, "'", collapse = ", ")
      ))
    }) |>
    dplyr::bind_rows() |>
    tibble::as_tibble() |>
    dplyr::distinct()
  log_step("Billing files: names for ",
           dplyr::n_distinct(billing_rows$npi), " of ", length(surgeon_ids),
           " surgeons", verbose = verbose)
  list(
    names = billing_rows |>
      dplyr::filter(!is.na(.data$last_name)) |>
      # some years store an empty initial as the text "NA", which isn't an N
      dplyr::mutate(middle_name = replace(.data$middle_name,
                                          .data$middle_name %in% "NA", NA)) |>
      dplyr::distinct(.data$npi, .data$first_name, .data$middle_name,
                      .data$last_name) |>
      dplyr::mutate(is_former = FALSE),
    places = dplyr::distinct(billing_rows, .data$npi, .data$city, .data$state),
    facts = dplyr::summarise(
      billing_rows, degree = only_value(read_degree(.data$degree_text)),
      name_suffix = only_value(read_suffix(.data$last_name)), .by = "npi"
    )
  )
}

#' @noRd
combine_surgeon_clues <- function(registry, billing, doctor_rows, surgeon_ids,
                                  verbose = TRUE) {
  # one row a surgeon; sources that disagree on a fact leave it unknown
  facts <- dplyr::bind_rows(registry$facts, billing$facts) |>
    dplyr::summarise(
      degree = only_value(.data$degree),
      name_suffix = only_value(.data$name_suffix),
      npi_year = only_value(.data$npi_year), .by = "npi"
    ) |>
    dplyr::left_join(
      dplyr::select(doctor_rows, npi = "Rndrng_NPI", "graduation_year"),
      by = "npi", relationship = "one-to-one"
    )
  surgeons <- list(
    names = dplyr::distinct(dplyr::bind_rows(registry$names, billing$names)),
    places = dplyr::distinct(dplyr::bind_rows(registry$places,
                                              billing$places)),
    facts = facts, specialties = registry$specialties
  )
  assertthat::assert_that(
    setequal(facts$npi, surgeon_ids),
    msg = paste("Stop. Nothing is known about",
                length(setdiff(surgeon_ids, facts$npi)), "surgeons")
  )
  log_step("Graduation year known for ",
           round(100 * mean(!is.na(facts$graduation_year)), 1),
           "%, degree for ", round(100 * mean(!is.na(facts$degree)), 1), "%",
           verbose = verbose)
  surgeons
}

# ---- Candidates and points ----

#' @noRd
refuse_outcome <- function(surgeons) {
  # what the study measures must never help to decide who someone is
  used_columns <- stringr::str_to_lower(
    unlist(purrr::map(surgeons[c("names", "places", "facts")], names),
           use.names = FALSE)
  )
  assertthat::assert_that(
    !any(used_columns %in% outcome_columns),
    msg = paste("Stop. A clue table has the study's outcome in it:",
                paste(intersect(used_columns, outcome_columns),
                      collapse = ", "))
  )
}

#' @noRd
split_surname <- function(rows, words_column) {
  rows |>
    dplyr::mutate(n_parts = stringr::str_count(.data[[words_column]], " ") + 1,
                  surname_part = stringr::str_split(.data[[words_column]],
                                                    " ")) |>
    tidyr::unnest("surname_part") |>
    dplyr::filter(nchar(.data$surname_part) >= 4)
}

#' @noRd
find_candidates <- function(board_list, surgeon_names, short_names) {
  known_names <- surgeon_names |>
    dplyr::mutate(first_key = clean_name(.data$first_name),
                  used_middle = clean_name(.data$middle_name),
                  last_key = clean_name(.data$last_name),
                  last_words = tidy_words(.data$last_name)) |>
    dplyr::filter(!is.na(.data$first_key), !is.na(.data$last_key)) |>
    dplyr::distinct(.data$npi, .data$first_key, .data$used_middle,
                    .data$last_key, .data$last_words, .data$is_former)
  board_names <- dplyr::select(board_list, "board_id", "first_key",
                               "middle_key", "last_key", "last_words")
  same_name <- known_names |>
    dplyr::inner_join(board_names, by = c("first_key", "last_key"),
                      relationship = "many-to-many") |>
    dplyr::mutate(name_kind = ifelse(.data$is_former, "Former surname",
                                     "Same name"))
  same_part <- split_surname(known_names, "last_words") |>
    dplyr::inner_join(split_surname(board_names, "last_words"),
                      by = c("first_key", "surname_part"),
                      relationship = "many-to-many",
                      suffix = c("_used", "_board")) |>
    dplyr::filter(pmax(.data$n_parts_used, .data$n_parts_board) > 1) |>
    dplyr::mutate(name_kind = "Part of a double surname")
  same_surname <- known_names |>
    dplyr::rename(used_first = "first_key") |>
    dplyr::inner_join(dplyr::rename(board_names, board_first = "first_key"),
                      by = "last_key", relationship = "many-to-many") |>
    dplyr::filter(
      paste(.data$used_first, .data$board_first) %in%
        c(paste(short_names$short_name, short_names$full_name),
          paste(short_names$full_name, short_names$short_name)) |
        dplyr::coalesce(nchar(.data$used_middle) >= 3 &
                          .data$used_middle == .data$board_first, FALSE) |
        dplyr::coalesce(nchar(.data$middle_key) >= 3 &
                          .data$middle_key == .data$used_first, FALSE)
    ) |>
    dplyr::mutate(name_kind = "Other first name")
  list(same_name, same_part, same_surname) |>
    purrr::map(function(found) {
      dplyr::transmute(found, .data$npi, .data$board_id,
                       name_kind = as.character(.data$name_kind))
    }) |>
    dplyr::bind_rows() |>
    # the closest kind of name counts, once
    dplyr::arrange(match(.data$name_kind, c(
      "Same name", "Former surname", "Part of a double surname",
      "Other first name"
    ))) |>
    dplyr::distinct(.data$npi, .data$board_id, .keep_all = TRUE)
}

#' @noRd
compare_clues <- function(candidates, board_list, surgeons) {
  surgeon_places <- surgeons$places |>
    dplyr::transmute(.data$npi, city = clean_name(.data$city),
                     state = stringr::str_to_upper(.data$state))
  used_middles <- surgeons$names |>
    dplyr::transmute(.data$npi, middle = clean_name(.data$middle_name)) |>
    dplyr::filter(!is.na(.data$middle)) |>
    dplyr::mutate(initial = substr(.data$middle, 1, 1)) |>
    dplyr::distinct()
  compared <- candidates |>
    dplyr::inner_join(board_list, by = "board_id",
                      relationship = "many-to-one") |>
    dplyr::left_join(surgeons$facts, by = "npi", relationship = "many-to-one")
  years_after <- compared$certified_year - compared$graduation_year
  npi_gap <- compared$certified_year - compared$npi_year
  initial_known <- compared$npi %in% used_middles$npi &
    !is.na(compared$middle_key) & compared$name_kind != "Other first name"
  compared |>
    dplyr::mutate(
      place_clue = dplyr::case_when(
        is.na(.data$board_state) | !.data$npi %in%
          surgeon_places$npi[!is.na(surgeon_places$state)] ~ "Unknown",
        !is.na(.data$board_city) &
          paste(.data$npi, .data$board_city, .data$board_state) %in%
            paste(surgeon_places$npi, surgeon_places$city,
                  surgeon_places$state) ~ "Same city",
        paste(.data$npi, .data$board_state) %in%
          paste(surgeon_places$npi, surgeon_places$state) ~ "Same state",
        TRUE ~ "Differs"
      ),
      timing_clue = dplyr::case_when(
        years_after <= 3 ~ "Too soon after graduation",
        years_after <= 16 ~ "Graduation fits",
        years_after > 16 ~ "Long after graduation",
        .data$npi_year >= 2008 & npi_gap >= 0 & npi_gap <= 9 ~ "NPI year fits",
        .data$npi_year >= 2008 & !is.na(npi_gap) ~ "NPI year is off",
        TRUE ~ "Unknown"
      ),
      degree_clue = dplyr::case_when(
        is.na(.data$board_degree) | is.na(.data$degree) ~ "Unknown",
        .data$board_degree == .data$degree ~ "Agrees", TRUE ~ "Differs"
      ),
      initial_clue = dplyr::case_when(
        !initial_known ~ "Unknown",
        nchar(.data$middle_key) > 1 &
          paste(.data$npi, .data$middle_key) %in%
            paste(used_middles$npi, used_middles$middle) ~ "Middle name agrees",
        paste(.data$npi, substr(.data$middle_key, 1, 1)) %in%
          paste(used_middles$npi, used_middles$initial) ~ "Initial agrees",
        TRUE ~ "Differs"
      ),
      suffix_differs = dplyr::coalesce(
        .data$board_suffix != .data$name_suffix, FALSE
      )
    )
}

#' @noRd
add_points <- function(compared) {
  points_for <- function(clue, choices) {
    dplyr::coalesce(unname(match_points[choices[clue]]), 0)
  }
  compared |>
    dplyr::mutate(
      clue_points =
        points_for(.data$place_clue, c(`Same city` = "same_city",
                                       `Same state` = "same_state",
                                       Differs = "place_differs")) +
        points_for(.data$timing_clue, c(
          `Graduation fits` = "graduation_fits",
          `Long after graduation` = "graduation_long",
          `Too soon after graduation` = "graduation_short",
          `NPI year is off` = "npi_year_off"
        )) +
        points_for(.data$degree_clue, c(Agrees = "degree_agrees",
                                        Differs = "degree_differs")) +
        points_for(.data$initial_clue, c(
          `Middle name agrees` = "middle_agrees",
          `Initial agrees` = "initial_agrees", Differs = "initial_differs"
        )) +
        .data$suffix_differs * match_points[["suffix_differs"]],
      name_points = ifelse(
        .data$name_kind == "Same name",
        match_points[["only_name"]] - log2(.data$n_same_name),
        match_points[["variant_name"]]
      ),
      points = round(.data$name_points + .data$clue_points, 6),
      # something from outside the name has to agree
      has_other_evidence =
        .data$place_clue %in% c("Same city", "Same state") |
          (.data$timing_clue == "Graduation fits" &
             .data$initial_clue %in% c("Middle name agrees",
                                       "Initial agrees")),
      held_because = dplyr::case_when(
        .data$degree_clue == "Differs" ~ "MD against DO: the degree differs",
        .data$timing_clue == "Too soon after graduation" ~
          "Certified too soon after graduation, or before",
        .data$timing_clue == "NPI year is off" ~
          "The NPI's year doesn't fit the certification",
        .data$initial_clue == "Differs" ~ "The middle initial differs",
        .data$suffix_differs ~ "Jr., Sr. or III differs"
      )
    )
}

#' @noRd
decide_candidates <- function(scored) {
  # one row a surgeon who has a candidate the clues don't speak against
  scored |>
    dplyr::filter(.data$points >= match_rule[["dropped_below"]]) |>
    dplyr::arrange(.data$npi, dplyr::desc(.data$points), .data$board_id) |>
    dplyr::summarise(
      board_id = dplyr::first(.data$board_id),
      name_kind = dplyr::first(.data$name_kind),
      lead = dplyr::first(.data$points) -
        dplyr::nth(.data$points, 2, default = -Inf),
      held_because = dplyr::first(.data$held_because),
      has_other_evidence = dplyr::first(.data$has_other_evidence),
      best_is_certified = dplyr::first(.data$is_urogynecologist),
      any_certified = any(.data$is_urogynecologist),
      n_candidates = dplyr::n(), points = dplyr::first(.data$points),
      .by = "npi"
    ) |>
    dplyr::mutate(
      reason = dplyr::case_when(
        !is.na(.data$held_because) ~ .data$held_because,
        !.data$has_other_evidence ~ "Only the name agrees",
        .data$lead < match_rule[["needed_lead"]] ~ "Another person is close",
        .data$points < match_rule[["needed_points"]] ~ "Too few clues agree"
      ),
      decision = ifelse(is.na(.data$reason), "Matched", "For review")
    )
}

#' @noRd
find_other_specialty <- function(specialties) {
  # 207V starts every OB/GYN code. 2088F0040X is a urologist's urogynecology
  if (is.null(specialties) || nrow(specialties) == 0) return(character())
  specialties |>
    dplyr::summarise(is_obgyn = any(
      stringr::str_detect(.data$taxonomy_code, "^207V|^2088F0040X$")
    ), .by = "npi") |>
    dplyr::filter(!.data$is_obgyn) |>
    dplyr::pull("npi")
}

#' Link surgeons to the OB/GYN board's list
#'
#' Finds everyone on the board's list who could be the surgeon by name, gives
#' points for the clues that agree or differ, and accepts a match only when one
#' person is clearly ahead, something besides the name agrees and nothing
#' contradicts it. Everything else stays open. See NPI_MATCHING_PLAN.md.
#'
#' @param board_list Tibble from `clean_board_list()`, one row a person.
#' @param surgeons List of three tibbles. `names` has `npi`, `first_name`,
#'   `middle_name`, `last_name` and `is_former`, one row for each name used.
#'   `places` has `npi`, `city` and `state`, one row for each place. `facts`
#'   has `npi`, `degree`, `name_suffix`, `graduation_year` and `npi_year`, one
#'   row a surgeon. The function stops if one of these holds sling counts, a
#'   specialty group or a certificate. An optional fourth, `specialties`, has
#'   `npi` and `taxonomy_code`. It can only turn a match into a review.
#' @param short_names Path to a CSV with `short_name` and `full_name`.
#' @param verbose Logical. Log inputs, steps and counts? Names and numbers of
#'   physicians are never logged.
#'
#' @return List of four: `decisions`, one row a surgeon with `decision`
#'   ("Matched", "For review" or "Unresolved"), `board_id`, `points`,
#'   `reason`, `is_urogynecologist` (NA unless matched), `could_be_certified`
#'   (a namesake on the list is certified) and `needs_a_person`;
#'   `candidates`, every candidate with its clues; and the two inputs.
#'
#' @importFrom assertthat assert_that
#' @importFrom dplyr mutate filter summarise left_join inner_join distinct
#' @importFrom purrr map
#' @importFrom stringr str_to_upper str_split str_remove_all
#' @importFrom stringi stri_trans_general
#' @importFrom tidyr unnest
#'
#' @examples
#' toy_list <- clean_board_list(tibble::tibble(
#'   abog_id = c("1", "2"), first = "Ann", middle = NA, last = "Madeup",
#'   suffix = NA, honorific = "MD", city = c("Denver", "Albany"),
#'   state = c("CO", "NY"), startdate = c("2010-12-01", "1990-12-01"),
#'   sub1startdate = NA_character_,
#'   subspecialty = c("Generalist", "Female Pelvic Medicine"), npi = NA
#' ), verbose = FALSE)
#' toy_surgeon <- function(home_state) {
#'   list(
#'     names = tibble::tibble(npi = "100", first_name = "ANN",
#'                            middle_name = NA, last_name = "MADEUP",
#'                            is_former = FALSE),
#'     places = tibble::tibble(npi = "100", city = "DENVER",
#'                             state = home_state),
#'     facts = tibble::tibble(npi = "100", degree = "MD", name_suffix = NA,
#'                            graduation_year = 2004L, npi_year = 2006L)
#'   )
#' }
#' name_file <- "inputs/common_short_names.csv"
#'
#' \dontrun{
#' # Example 1: place and graduation tell two people with one name apart
#' match_board_list(board_list = toy_list, surgeons = toy_surgeon("CO"),
#'                  short_names = name_file, verbose = FALSE)$decisions |>
#'   dplyr::select(decision, board_id, is_urogynecologist)
#' #>   decision board_id is_urogynecologist
#' #> 1 Matched  1        FALSE
#'
#' # Example 2: with no place, only the name agrees, so nobody is picked
#' match_board_list(board_list = toy_list,
#'                  surgeons = toy_surgeon(NA_character_),
#'                  short_names = name_file, verbose = FALSE)$decisions |>
#'   dplyr::select(decision, reason)
#' #>   decision   reason
#' #> 1 For review Only the name agrees
#'
#' # Example 3: a table with sling counts in it is refused
#' with_slings <- toy_surgeon("NY")
#' with_slings$facts$n_services <- 40
#' try(match_board_list(board_list = toy_list, surgeons = with_slings,
#'                      short_names = name_file, verbose = TRUE))
#' #> Error : Stop. A clue table has the study's outcome in it: n_services
#' }
#' @export
match_board_list <- function(board_list, surgeons,
                             short_names = "inputs/common_short_names.csv",
                             verbose = TRUE) {
  check_verbose(verbose)
  assertthat::assert_that(
    is.data.frame(board_list), is.list(surgeons),
    all(c("names", "places", "facts") %in% names(surgeons)),
    file.exists(short_names)
  )
  refuse_outcome(surgeons)
  check_table(dplyr::select(surgeons$facts, "npi"), "npi", "npi", "Surgeons")
  log_step("Matching ", nrow(surgeons$facts), " surgeons to ",
           nrow(board_list), " people", verbose = verbose)
  short_name_rows <- readr::read_csv(
    short_names, col_types = readr::cols(.default = readr::col_character())
  )
  scored <- find_candidates(board_list, surgeons$names, short_name_rows) |>
    compare_clues(board_list, surgeons) |>
    add_points()
  log_step("Candidates by name: ", nrow(scored), " pairs", verbose = verbose)
  decided <- decide_candidates(scored)
  other_specialty <- find_other_specialty(surgeons$specialties)
  could_be_certified <- unique(scored$npi[scored$is_urogynecologist])
  claimed_twice <- decided$board_id[decided$decision == "Matched"]
  claimed_twice <- unique(claimed_twice[duplicated(claimed_twice)])
  decisions <- dplyr::select(surgeons$facts, "npi") |>
    dplyr::left_join(decided, by = "npi", relationship = "one-to-one") |>
    dplyr::mutate(
      shares_person = .data$decision %in% "Matched" &
        .data$board_id %in% claimed_twice,
      is_other_specialty = .data$decision %in% "Matched" &
        .data$npi %in% other_specialty,
      reason = dplyr::case_when(
        is.na(.data$decision) & .data$npi %in% scored$npi ~
          "The clues speak against everyone with the name",
        is.na(.data$decision) ~ "Nobody on the list has the name",
        .data$shares_person ~ "Another surgeon claims the same person",
        .data$is_other_specialty ~ "The registry shows no OB/GYN specialty",
        TRUE ~ .data$reason
      ),
      decision = dplyr::case_when(
        is.na(.data$decision) ~ "Unresolved",
        .data$shares_person | .data$is_other_specialty ~ "For review",
        TRUE ~ .data$decision
      ),
      # unknown unless matched: an open link doesn't mean "not certified"
      is_urogynecologist = ifelse(.data$decision == "Matched",
                                  .data$best_is_certified, NA),
      could_be_certified = .data$npi %in% could_be_certified,
      needs_a_person = .data$decision == "For review" & .data$any_certified
    ) |>
    dplyr::select("npi", "decision", "reason", "board_id", "points", "lead",
                  "n_candidates", "name_kind", "is_urogynecologist",
                  "could_be_certified", "needs_a_person")
  assertthat::assert_that(nrow(decisions) == nrow(surgeons$facts))
  log_table(count_masked(decisions$decision, "decision"), "Decisions", verbose)
  list(decisions = decisions, candidates = scored, board_list = board_list,
       surgeons = surgeons)
}

#' @noRd
estimate_false_matches <- function(matched, verbose = TRUE) {
  # take each matched person off the list: is someone else then matched?
  accepted <- matched$decisions |>
    dplyr::filter(.data$decision == "Matched") |>
    dplyr::select("npi", matched_id = "board_id", matched_kind = "name_kind")
  matched_again <- matched$candidates |>
    dplyr::inner_join(accepted, by = "npi", relationship = "many-to-one") |>
    dplyr::filter(.data$board_id != .data$matched_id) |>
    dplyr::mutate(
      n_same_name = .data$n_same_name -
        (.data$name_kind == "Same name" & .data$matched_kind == "Same name"),
      n_same_name = pmax(.data$n_same_name, 1)
    ) |>
    add_points() |>
    decide_candidates() |>
    dplyr::filter(.data$decision == "Matched")
  false_matches <- tibble::tibble(
    n_matched = nrow(accepted),
    pct_matched_again = 100 * nrow(matched_again) / nrow(accepted)
  )
  log_table(false_matches, "Matched to someone else once removed", verbose)
  false_matches
}

#' @noRd
count_masked <- function(values, column_name) {
  counts <- tibble::tibble(value = values) |>
    dplyr::count(.data$value, name = "n_physicians") |>
    dplyr::mutate(n_physicians = mask_one_way(.data$n_physicians))
  dplyr::rename(counts, dplyr::all_of(stats::setNames("value", column_name)))
}
