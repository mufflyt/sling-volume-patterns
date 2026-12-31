# Written before R/27_npi_matching.R, from NPI_MATCHING_PLAN.md.
# Every person, place and number is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)
short_names_path <- testthat::test_path("..", "..", "inputs",
                                        "common_short_names.csv")
urogynecology <- "Female Pelvic Medicine & Reconstructive Surgery"

# ---- small builders ----
make_roster <- function(...) {
  person <- function(abog_id, first, last, middle = NA, suffix = NA,
                     honorific = "MD", city = "Denver", state = "CO",
                     certified = "2010", subspecialty = "Generalist",
                     npi = NA) {
    tibble::tibble(
      abog_id = as.character(abog_id), first, middle = as.character(middle),
      last, suffix = as.character(suffix), honorific, city, state,
      startdate = ifelse(is.na(certified), NA_character_,
                         paste0(certified, "-12-01T00:00:00Z")),
      sub1startdate = NA_character_, subspecialty, npi = as.character(npi)
    )
  }
  purrr::map(list(...), function(one) do.call(person, one)) |>
    dplyr::bind_rows()
}
make_surgeon <- function(npi, first, last, middle = NA, other_last = NA,
                         suffix = NA, degree = "MD", city = "Denver",
                         state = "CO", graduated = 2004, npi_year = 2006) {
  list(
    names = dplyr::bind_rows(
      tibble::tibble(npi = as.character(npi), first_name = first,
                     middle_name = as.character(middle), last_name = last,
                     is_former = FALSE),
      tibble::tibble(npi = as.character(npi), first_name = first,
                     middle_name = NA_character_,
                     last_name = as.character(other_last), is_former = TRUE)
    ) |>
      dplyr::filter(!is.na(.data$last_name)),
    places = tibble::tibble(npi = as.character(npi), city, state),
    facts = tibble::tibble(
      npi = as.character(npi), degree = as.character(degree),
      name_suffix = as.character(suffix),
      graduation_year = as.integer(graduated), npi_year = as.integer(npi_year)
    )
  )
}
join_surgeons <- function(...) {
  purrr::list_transpose(list(...), simplify = FALSE) |>
    purrr::map(dplyr::bind_rows)
}
match_quietly <- function(roster, surgeons) {
  match_board_list(board_list = clean_board_list(roster, FALSE),
                   surgeons = surgeons, short_names = short_names_path,
                   verbose = FALSE)
}
decide_one <- function(roster, surgeons) {
  match_quietly(roster, surgeons)$decisions
}

# ---- names ----
testthat::test_that("names are compared without accents, marks or degrees", {
  testthat::expect_equal(
    clean_name(c("O'Brien", "Mu\u00f1oz", "Van de Ven", "Smith-Jones",
                 "MADEUP, MD", NA, "")),
    c("OBRIEN", "MUNOZ", "VANDEVEN", "SMITHJONES", "MADEUP", NA, NA)
  )
  testthat::expect_equal(clean_name("Madeup Jr."), "MADEUP")
  testthat::expect_equal(clean_name("Madeup III"), "MADEUP")
})

testthat::test_that("a surname that looks like a degree or suffix is kept", {
  # Hall of Shame: "MA", "DO" and "SENIOR" are also surnames
  testthat::expect_equal(clean_name(c("Ma", "Do", "Senior")),
                         c("MA", "DO", "SENIOR"))
})

testthat::test_that("degrees are read in every spelling", {
  testthat::expect_equal(
    read_degree(c("M.D.", "MD, MPH", "D.O.", "DO", "MBBS", "PhD", NA,
                  "MD DO", "M D", "DOCTOR")),
    c("MD", "MD", "DO", "DO", "MD", NA, NA, NA, "MD", NA)
  )
})

# ---- one surgeon at a time ----
testthat::test_that("the only person with the name, all clues agreeing", {
  decided <- decide_one(make_roster(list(1, "Ann", "Madeup", "B")),
                        make_surgeon(100, "ANN", "MADEUP", "BETH"))
  testthat::expect_equal(decided$decision, "Matched")
  testthat::expect_equal(decided$board_id, "1")
  testthat::expect_equal(decided$points, 5 + 2.2 + 1 + 0.1 + 2.2)
})

testthat::test_that("a surgeon who moved is matched only on strong clues", {
  moved_to <- function(middle, used_middle) {
    decide_one(
      make_roster(list(1, "Ann", "Madeup", middle, state = "NY",
                       city = "Albany")),
      make_surgeon(100, "ANN", "MADEUP", used_middle)
    )
  }
  # graduation and the initial agree, but the place speaks against it
  testthat::expect_equal(moved_to("B", "B")$decision, "For review")
  testthat::expect_equal(moved_to("B", "B")$points, 5 - 2.8 + 1 + 0.1 + 2.2)
  testthat::expect_equal(moved_to("Beth", "BETH")$points,
                         5 - 2.8 + 1 + 0.1 + 2.9)
})

testthat::test_that("any state the surgeon ever used counts", {
  surgeon <- make_surgeon(100, "ANN", "MADEUP")
  surgeon$places <- tibble::tibble(npi = "100", city = c("Denver", "Reno"),
                                   state = c("CO", "NV"))
  roster <- make_roster(list(1, "Ann", "Madeup", state = "NV", city = "Elko"))
  testthat::expect_equal(decide_one(roster, surgeon)$points,
                         5 + 1 + 1 + 0.1)
})

testthat::test_that("two people with one name are told apart by state", {
  roster <- make_roster(
    list(1, "Ann", "Madeup", state = "CO"),
    list(2, "Ann", "Madeup", state = "NY", city = "Albany",
         certified = "1985", subspecialty = urogynecology)
  )
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP"))
  testthat::expect_equal(decided$board_id, "1")
  testthat::expect_equal(decided$decision, "Matched")
})

testthat::test_that("a real tie is set aside, never picked", {
  roster <- make_roster(list(1, "Ann", "Madeup"),
                        list(2, "Ann", "Madeup", certified = "2011",
                             subspecialty = urogynecology))
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP"))
  testthat::expect_equal(decided$decision, "For review")
  testthat::expect_true(decided$needs_a_person)
})

testthat::test_that("a tie between two generalists needs nobody", {
  roster <- make_roster(list(1, "Ann", "Madeup"),
                        list(2, "Ann", "Madeup", certified = "2011"))
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP"))
  testthat::expect_equal(decided$decision, "For review")
  testthat::expect_false(decided$needs_a_person)
})

testthat::test_that("certified before graduating is never automatic", {
  # Hall of Shame: 31 current matches were certified before or within three
  # years after medical school
  roster <- make_roster(list(1, "Ann", "Madeup", "B", certified = "1990"))
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP", "B"))
  testthat::expect_equal(decided$decision, "For review")
  testthat::expect_match(decided$reason, "graduation")
})

testthat::test_that("the limits of the graduation gap are as planned", {
  points_for <- function(graduated) {
    decide_one(make_roster(list(1, "Ann", "Madeup", certified = "2010")),
               make_surgeon(100, "ANN", "MADEUP", graduated = graduated,
                            npi_year = NA))$points
  }
  without <- 5 + 2.2 + 0.1
  testthat::expect_equal(points_for(2007), without - 3.6)
  testthat::expect_equal(points_for(2006), without + 1)
  testthat::expect_equal(points_for(1994), without + 1)
  testthat::expect_equal(points_for(1993), without - 3.9)
})

testthat::test_that("the NPI year is used only from 2008, without graduation", {
  points_for <- function(npi_year, graduated = NA) {
    decide_one(make_roster(list(1, "Ann", "Madeup", certified = "2015")),
               make_surgeon(100, "ANN", "MADEUP", graduated = graduated,
                            npi_year = npi_year))$points
  }
  without <- 5 + 2.2 + 0.1
  testthat::expect_equal(points_for(2006), without)
  # it can speak against a match, never for one
  testthat::expect_equal(points_for(2009), without)
  testthat::expect_equal(points_for(2016), without - 2.7)
  testthat::expect_equal(points_for(2005), without)
  testthat::expect_equal(points_for(2016, graduated = 2009), without + 1)
})

testthat::test_that("an NPI year that doesn't fit blocks acceptance", {
  decided <- decide_one(
    make_roster(list(1, "Ann", "Madeup", "Beth", certified = "2015")),
    make_surgeon(100, "ANN", "MADEUP", "BETH", graduated = NA,
                 npi_year = 2016)
  )
  testthat::expect_equal(decided$points, 5 + 2.2 - 2.7 + 0.1 + 2.9)
  testthat::expect_equal(decided$decision, "For review")
  testthat::expect_match(decided$reason, "NPI's year")
})

testthat::test_that("MD against DO, or another middle initial, is held", {
  roster <- make_roster(list(1, "Ann", "Madeup", "B"))
  as_do <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP", "B",
                                           degree = "DO"))
  testthat::expect_equal(as_do$decision, "For review")
  testthat::expect_match(as_do$reason, "degree")
  other_initial <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP", "C"))
  testthat::expect_equal(other_initial$decision, "For review")
  testthat::expect_match(other_initial$reason, "middle initial")
})

testthat::test_that("a former surname or a double surname can match", {
  roster <- make_roster(list(1, "Ann", "Maiden", "B"),
                        list(2, "Beth", "Double-Madeup", "Cleo"))
  decided <- decide_one(roster, join_surgeons(
    make_surgeon(100, "ANN", "MARRIED", "B", other_last = "MAIDEN"),
    make_surgeon(200, "BETH", "MADEUP", "CLEO")
  ))
  testthat::expect_equal(decided$decision, c("Matched", "Matched"))
  testthat::expect_equal(decided$board_id, c("1", "2"))
})

testthat::test_that("a short first name can match, a wrong one cannot", {
  roster <- make_roster(list(1, "William", "Madeup"), list(2, "Carl", "Other"))
  decided <- decide_one(roster, join_surgeons(
    make_surgeon(100, "BILL", "MADEUP"), make_surgeon(200, "CAROL", "OTHER")
  ))
  testthat::expect_equal(decided$decision, c("For review", "Unresolved"))
  testthat::expect_equal(decided$board_id[1], "1")
})

testthat::test_that("clues that all speak against the name drop it", {
  roster <- make_roster(list(1, "Ann", "Madeup", state = "NY",
                             city = "Albany", certified = "1980"))
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP"))
  testthat::expect_equal(decided$decision, "Unresolved")
})

testthat::test_that("father and son are told apart", {
  # Hall of Shame: one name, one city, two physicians
  roster <- readr::read_csv(
    testthat::test_path("fixtures", "father_and_son_hall_of_shame.csv"),
    col_types = readr::cols(.default = readr::col_character())
  )
  decided <- decide_one(roster, join_surgeons(
    make_surgeon(100, "ROBERT", "MADEUP", "A", graduated = 2006),
    make_surgeon(200, "ROBERT", "MADEUP", "A", graduated = 1979),
    make_surgeon(300, "ROBERT", "MADEUP", "A", graduated = NA)
  ))
  # nobody is linked to the wrong one, and without a graduation year both stay
  testthat::expect_equal(decided$board_id[1:2], c("902", "901"))
  testthat::expect_equal(decided$decision[3], "For review")
})

testthat::test_that("two surgeons cannot be the same person", {
  roster <- make_roster(list(1, "Ann", "Madeup"))
  decided <- decide_one(roster, join_surgeons(
    make_surgeon(100, "ANN", "MADEUP"), make_surgeon(200, "ANN", "MADEUP")
  ))
  testthat::expect_equal(decided$decision, rep("For review", 2))
  testthat::expect_match(decided$reason, "Another surgeon")
})

testthat::test_that("two entries are one person only if all is the same", {
  listed_twice <- function(...) {
    nrow(clean_board_list(make_roster(
      list(1, "Ann", "Madeup", "Beth"),
      utils::modifyList(list(2, "Ann", "Madeup", "Beth",
                             subspecialty = urogynecology), list(...))
    ), FALSE))
  }
  testthat::expect_equal(listed_twice(), 1)
  testthat::expect_equal(listed_twice(city = "Boulder"), 2)
  testthat::expect_equal(listed_twice(state = "NY"), 2)
  testthat::expect_equal(listed_twice(certified = "2011"), 2)
  # an initial, or no middle name, isn't enough
  with_middle <- function(middle) {
    nrow(clean_board_list(make_roster(list(1, "Ann", "Madeup", middle),
                                      list(2, "Ann", "Madeup", middle)),
                          FALSE))
  }
  testthat::expect_equal(with_middle("B"), 2)
  testthat::expect_equal(with_middle(NA), 2)
  testthat::expect_equal(with_middle("Beth"), 1)
})

testthat::test_that("one person listed twice keeps the certificate", {
  roster <- make_roster(list(1, "Ann", "Madeup", "Beth"),
                        list(2, "Ann", "Madeup", "Beth",
                             subspecialty = urogynecology))
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP", "BETH"))
  testthat::expect_equal(decided$decision, "Matched")
  testthat::expect_true(decided$is_urogynecologist)
})

testthat::test_that("missing clues give no points either way", {
  roster <- make_roster(list(1, "Ann", "Madeup", honorific = NA,
                             certified = NA, city = NA, state = NA))
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP"))
  testthat::expect_equal(decided$points, 5)
  # Hall of Shame: version 1 accepted a unique name with nothing else
  testthat::expect_equal(decided$decision, "For review")
  testthat::expect_match(decided$reason, "Only the name")
})

testthat::test_that("a table with the outcome in it is refused", {
  surgeon <- make_surgeon(100, "ANN", "MADEUP")
  roster <- make_roster(list(1, "Ann", "Madeup"))
  with_slings <- surgeon
  with_slings$facts$Tot_Srvcs <- 40
  testthat::expect_error(match_quietly(roster, with_slings), "outcome")
  with_group <- surgeon
  with_group$places$specialty_group <- "Urology"
  testthat::expect_error(match_quietly(roster, with_group), "outcome")
})

testthat::test_that("every surgeon gets exactly one decision", {
  roster <- make_roster(list(1, "Ann", "Madeup"), list(2, "Ann", "Madeup"))
  surgeons <- join_surgeons(make_surgeon(100, "ANN", "MADEUP"),
                            make_surgeon(200, "NOBODY", "HERE"))
  decided <- decide_one(roster, surgeons)
  testthat::expect_equal(sort(decided$npi), c("100", "200"))
  testthat::expect_equal(anyDuplicated(decided$npi), 0)
})

# ---- where the truth is known ----
simulate_world <- function(n_people = 6000, n_surgeons = 900, seed = 57288) {
  # common names are common, people move and marry, some surgeons aren't listed
  set.seed(seed)
  as_word <- function(number, start) {
    paste0(start, LETTERS[1 + number %/% 676 %% 26],
           LETTERS[1 + number %/% 26 %% 26], LETTERS[1 + number %% 26], "ON")
  }
  pick_name <- function(n, n_names, start) {
    as_word(sample.int(n_names, n, TRUE, prob = 1 / seq_len(n_names)^0.8),
            start)
  }
  everyone <- tibble::tibble(
    abog_id = as.character(seq_len(n_people)),
    first = pick_name(n_people, 300, "F"),
    middle = ifelse(stats::runif(n_people) < 0.7,
                    sample(LETTERS, n_people, TRUE), NA),
    last = pick_name(n_people, 2500, "L"),
    suffix = NA_character_,
    honorific = ifelse(stats::runif(n_people) < 0.06, "D.O.", "M.D."),
    state = sample(state.abb, n_people, TRUE,
                   prob = 1 / seq_along(state.abb)),
    certified = sample(1975:2018, n_people, TRUE),
    subspecialty = ifelse(stats::runif(n_people) < 0.1, urogynecology,
                          "Generalist"),
    graduated = .data$certified - sample(5:11, n_people, TRUE)
  ) |>
    dplyr::mutate(city = paste0(.data$state, "TOWN", sample(1:12, n_people,
                                                          TRUE)))
  surgeons <- dplyr::slice_sample(everyone, n = n_surgeons) |>
    dplyr::mutate(npi = as.character(1e9 + dplyr::row_number()))
  # one in twelve is certified elsewhere and is not on the list
  unlisted <- surgeons$abog_id[seq_len(n_surgeons / 12)]
  moved <- stats::runif(n_surgeons) < 0.15
  married <- stats::runif(n_surgeons) < 0.05
  shown <- surgeons |>
    dplyr::mutate(
      now_state = ifelse(moved, sample(state.abb, n_surgeons, TRUE),
                         .data$state),
      now_city = ifelse(moved, "ELSEWHERE", .data$city),
      now_last = ifelse(married, pick_name(n_surgeons, 2500, "L"),
                        .data$last),
      now_middle = ifelse(stats::runif(n_surgeons) < 0.3, NA, .data$middle),
      now_graduated = ifelse(stats::runif(n_surgeons) < 0.12, NA,
                             .data$graduated)
    )
  list(
    roster = everyone |>
      dplyr::filter(!.data$abog_id %in% unlisted) |>
      dplyr::transmute(
        .data$abog_id, .data$first, .data$middle, .data$last, .data$suffix,
        .data$honorific, .data$city, .data$state,
        startdate = paste0(.data$certified, "-12-01"),
        sub1startdate = NA_character_, .data$subspecialty,
        npi = NA_character_
      ),
    surgeons = list(
      names = dplyr::bind_rows(
        dplyr::transmute(shown, .data$npi, first_name = .data$first,
                         middle_name = .data$now_middle,
                         last_name = .data$now_last, is_former = FALSE),
        dplyr::transmute(shown, .data$npi, first_name = .data$first,
                         middle_name = NA_character_, last_name = .data$last,
                         is_former = TRUE)[married, ]
      ),
      places = dplyr::transmute(shown, .data$npi, city = .data$now_city,
                                state = .data$now_state),
      facts = dplyr::transmute(
        shown, .data$npi, degree = read_degree(.data$honorific),
        name_suffix = NA_character_,
        graduation_year = as.integer(.data$now_graduated),
        npi_year = 2006L
      )
    ),
    truth = dplyr::transmute(
      surgeons, .data$npi,
      true_id = ifelse(.data$abog_id %in% unlisted, NA, .data$abog_id)
    )
  )
}
made_up <- simulate_world()
made_up_matched <- match_quietly(made_up$roster, made_up$surgeons)

testthat::test_that("few automatic matches are wrong when names are shared", {
  judged <- dplyr::inner_join(made_up_matched$decisions, made_up$truth,
                              by = "npi", relationship = "one-to-one")
  automatic <- dplyr::filter(judged, .data$decision == "Matched")
  wrong <- mean(is.na(automatic$true_id) |
                  automatic$board_id != automatic$true_id)
  found <- nrow(automatic) / sum(!is.na(judged$true_id))
  message(sprintf("Made-up truth: %.1f%% wrong, %.1f%% found", 100 * wrong,
                  100 * found))
  testthat::expect_lt(wrong, 0.005)
  testthat::expect_gt(found, 0.60)
})

testthat::test_that("the new rule is wrong less often than names alone", {
  name_only <- made_up$surgeons$names |>
    dplyr::filter(!.data$is_former) |>
    dplyr::inner_join(made_up$roster |>
                        dplyr::select("abog_id", "first", "last") |>
                        dplyr::distinct(.data$first, .data$last,
                                        .keep_all = TRUE),
                      by = c(first_name = "first", last_name = "last")) |>
    dplyr::inner_join(made_up$truth, by = "npi")
  wrong_by_name <- mean(is.na(name_only$true_id) |
                          name_only$abog_id != name_only$true_id)
  testthat::expect_gt(wrong_by_name, 0.1)
})

testthat::test_that("the false-match check agrees with the truth", {
  estimated <- estimate_false_matches(made_up_matched, FALSE)
  testthat::expect_lt(estimated$pct_matched_again, 3)
  testthat::expect_gte(estimated$pct_matched_again, 0)
})

# ---- reading the files ----
make_nppes <- function(drop_column = NULL) {
  nppes_path <- tempfile("npidata_pfile_", fileext = ".csv")
  licence_names <- paste0("Provider License Number State Code_", 1:15)
  tibble::tibble(
    NPI = c("1000000100", "1000000200", "1999999999"),
    `Provider Last Name (Legal Name)` = c("MARRIED", "MADEUP JR", "NOBODY"),
    `Provider First Name` = c("ANN", "BO", "NED"),
    `Provider Middle Name` = c("BETH", NA, NA),
    `Provider Name Suffix Text` = NA_character_,
    `Provider Credential Text` = c("M.D.", "D.O.", "MD"),
    `Provider Other Last Name` = c("MAIDEN", NA, NA),
    `Provider Other First Name` = NA_character_,
    `Provider Other Middle Name` = NA_character_,
    `Provider Enumeration Date` = c("05/23/2006", "07/01/2009", "01/01/2010"),
    `Provider Business Practice Location Address City Name` = "DENVER",
    `Provider Business Practice Location Address State Name` = "CO",
    `Provider Business Mailing Address City Name` = "RENO",
    `Provider Business Mailing Address State Name` = "NV"
  ) |>
    dplyr::bind_cols(tibble::as_tibble(stats::setNames(
      c(list(c("207V00000X", "207VF0040X", NA)),
        rep(list(rep(NA_character_, 3)), 14)),
      paste0("Healthcare Provider Taxonomy Code_", 1:15)
    ))) |>
    dplyr::bind_cols(tibble::as_tibble(stats::setNames(
      c(list(c("NY", NA, NA)), rep(list(rep(NA_character_, 3)), 14)),
      licence_names
    ))) |>
    dplyr::select(-dplyr::any_of(drop_column)) |>
    readr::write_csv(nppes_path, na = "")
  nppes_path
}

testthat::test_that("the registry gives names, states and the NPI year", {
  registry <- read_registry_clues(make_nppes(), c("1000000100", "1000000200"),
                                  FALSE)
  testthat::expect_setequal(registry$names$last_name,
                            c("MARRIED", "MAIDEN", "MADEUP JR"))
  testthat::expect_setequal(
    registry$places$state[registry$places$npi == "1000000100"],
    c("CO", "NV", "NY")
  )
  testthat::expect_equal(registry$facts$npi_year, c(2006L, 2009L))
  testthat::expect_equal(registry$facts$degree, c("MD", "DO"))
  testthat::expect_equal(registry$facts$name_suffix, c(NA, "JR"))
  testthat::expect_setequal(registry$specialties$taxonomy_code,
                            c("207V00000X", "207VF0040X"))
})

testthat::test_that("a registry file without a needed column stops", {
  testthat::expect_error(
    read_registry_clues(make_nppes("Provider Other Last Name"),
                        "1000000100", FALSE),
    "no column provider other last name"
  )
})

testthat::test_that("Medicare's own names and places are read for each year", {
  connection <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(connection))
  purrr::walk(2013:2014, function(year) {
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_by_service_", year),
      tibble::tibble(
        Rndrng_NPI = c("1000000100", "1000000999"),
        Rndrng_Prvdr_Last_Org_Name = ifelse(year == 2013, "Maiden",
                                            "Married"),
        Rndrng_Prvdr_First_Name = "Ann", Rndrng_Prvdr_MI = "B",
        Rndrng_Prvdr_Crdntls = "MD", Rndrng_Prvdr_City = "Denver",
        Rndrng_Prvdr_State_Abrvtn = ifelse(year == 2013, "NY", "CO")
      )
    )
  })
  billing <- read_billing_clues(connection, "1000000100", 2013:2014, FALSE)
  testthat::expect_setequal(billing$names$last_name, c("Maiden", "Married"))
  testthat::expect_setequal(billing$places$state, c("NY", "CO"))
  testthat::expect_true(all(billing$names$npi == "1000000100"))
})

testthat::test_that("the text NA is a missing middle initial, not an N", {
  connection <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(connection))
  DBI::dbWriteTable(
    connection, "medicare_part_b_by_service_2013",
    tibble::tibble(
      Rndrng_NPI = c("1000000100", "1000000200"),
      Rndrng_Prvdr_Last_Org_Name = c("Madeup", "NA"),
      Rndrng_Prvdr_First_Name = "Ann", Rndrng_Prvdr_MI = c("NA", "N"),
      Rndrng_Prvdr_Crdntls = "MD", Rndrng_Prvdr_City = "Denver",
      Rndrng_Prvdr_State_Abrvtn = "CO"
    )
  )
  billing <- read_billing_clues(connection, c("1000000100", "1000000200"),
                                2013, FALSE)
  found <- dplyr::arrange(billing$names, .data$npi)
  testthat::expect_identical(found$middle_name, c(NA, "N"))
  # NA is also a surname
  testthat::expect_identical(found$last_name, c("Madeup", "NA"))

  # and so it can't disagree with the middle name on the list
  surgeon <- make_surgeon(100, "ANN", "MADEUP")
  surgeon$names$middle_name <- found$middle_name[1]
  compared <- match_quietly(
    make_roster(list(1, "Ann", "Madeup", "Elaine")), surgeon
  )
  testthat::expect_identical(compared$candidates$initial_clue, "Unknown")
})

# ---- added after changing the code on purpose showed gaps in the tests ----
testthat::test_that("a shared name earns less than a unique one", {
  roster <- make_roster(list(1, "Ann", "Madeup"),
                        list(2, "Ann", "Madeup", state = "NY", city = "Albany"),
                        list(3, "Ann", "Madeup", state = "TX", city = "Waco"),
                        list(4, "Ann", "Madeup", state = "UT", city = "Provo"))
  testthat::expect_equal(
    decide_one(roster, make_surgeon(100, "ANN", "MADEUP"))$points,
    5 - 2 + 2.2 + 1 + 0.1
  )
})

testthat::test_that("junior against senior is never automatic", {
  roster <- make_roster(list(1, "Ann", "Madeup", "B", suffix = "Jr."))
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP", "B",
                                             suffix = "SR"))
  testthat::expect_equal(decided$decision, "For review")
  testthat::expect_match(decided$reason, "Jr.")
})

testthat::test_that("a short part of a surname is not enough", {
  roster <- make_roster(list(1, "Ann", "De la Cruz"))
  testthat::expect_equal(
    decide_one(roster, make_surgeon(100, "ANN", "DE LA ROSA"))$decision,
    "Unresolved"
  )
})

testthat::test_that("the list's code for no date is not a date", {
  roster <- make_roster(list(1, "Ann", "Madeup", certified = "1900"))
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP"))
  testthat::expect_equal(decided$points, 5 + 2.2 + 0.1)
})

testthat::test_that("a physician whose surname is Na is not lost", {
  # Hall of Shame: R reads the surname "NA" as a missing value
  list_path <- tempfile(fileext = ".csv")
  make_roster(list(1, "Ann", "Madeup", npi = "1000000100"),
              list(2, "Beth", "Lost")) |>
    dplyr::mutate(last = dplyr::recode(.data$last, Lost = "NA")) |>
    readr::write_csv(list_path, na = "")
  board_list <- clean_board_list(read_board_list(list_path, FALSE), FALSE)
  testthat::expect_true("NA" %in% board_list$last_key)
})

testthat::test_that("the false-match check counts who is left on the list", {
  # with the right person gone, the other one is the only person of that name
  roster <- make_roster(list(1, "Ann", "Madeup", "Beth"),
                        list(2, "Ann", "Madeup", state = "NY", city = "Albany",
                             certified = "1980"))
  matched <- match_quietly(roster, make_surgeon(100, "ANN", "MADEUP", "BETH"))
  testthat::expect_equal(matched$decisions$decision, "Matched")
  testthat::expect_equal(
    estimate_false_matches(matched, FALSE)$pct_matched_again, 0
  )
  # had the other person fit as well as this, the check would have to say so
  is_other <- matched$candidates$board_id == "2"
  matched$candidates$place_clue[is_other] <- "Same city"
  matched$candidates$timing_clue[is_other] <- "Graduation fits"
  testthat::expect_equal(
    estimate_false_matches(matched, FALSE)$pct_matched_again, 100
  )
})

# ---- version 2 of the plan ----
testthat::test_that("state and city are one clue, not two", {
  points_in <- function(city, state) {
    decide_one(make_roster(list(1, "Ann", "Madeup", city = city,
                                state = state)),
               make_surgeon(100, "ANN", "MADEUP", graduated = NA,
                            npi_year = NA))$points
  }
  testthat::expect_equal(points_in("Denver", "CO"), 5 + 2.2 + 0.1)
  testthat::expect_equal(points_in("Boulder", "CO"), 5 + 1 + 0.1)
  # the same city name in another state is another place
  testthat::expect_equal(points_in("Denver", "NC"), 5 - 2.8 + 0.1)
})

testthat::test_that("graduation alone doesn't back up a name", {
  surgeon <- make_surgeon(100, "ANN", "MADEUP", "BETH", state = NA, city = NA)
  roster <- make_roster(list(1, "Ann", "Madeup", "Beth"))
  testthat::expect_equal(decide_one(roster, surgeon)$decision, "Matched")
  # without the middle name only the name and a common gap agree
  no_middle <- make_surgeon(100, "ANN", "MADEUP", state = NA, city = NA)
  testthat::expect_match(decide_one(roster, no_middle)$reason,
                         "Only the name")
  # nor does a middle name alone, because it is part of the name
  no_year <- make_surgeon(100, "ANN", "MADEUP", "BETH", state = NA, city = NA,
                          graduated = NA, npi_year = NA)
  testthat::expect_match(decide_one(roster, no_year)$reason, "Only the name")
})

testthat::test_that("the lead has to be as large as planned", {
  # one is in the city; the other is elsewhere, but everything else fits
  roster <- make_roster(
    list(1, "Ann", "Madeup", "Beth"),
    list(2, "Ann", "Madeup", state = "NY", city = "Albany")
  )
  decided <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP", "BETH"))
  testthat::expect_equal(decided$lead, 2.2 + 2.9 + 2.8)
  testthat::expect_equal(decided$decision, "Matched")
  closer <- decide_one(roster, make_surgeon(100, "ANN", "MADEUP"))
  testthat::expect_equal(closer$lead, 2.2 + 2.8)
  testthat::expect_match(closer$reason, "Another person is close")
})

testthat::test_that("an open link never says that someone isn't certified", {
  # Hall of Shame: version 1 called these "not on the list" and counted them
  # as general OB/GYNs
  roster <- make_roster(
    list(1, "Ann", "Madeup"),
    list(2, "Beth", "Farmade", state = "NY", city = "Albany",
         certified = "1980", subspecialty = urogynecology)
  )
  decided <- decide_one(roster, join_surgeons(
    make_surgeon(100, "NOBODY", "HERE"), make_surgeon(200, "BETH", "FARMADE")
  ))
  testthat::expect_equal(decided$decision, rep("Unresolved", 2))
  testthat::expect_true(all(is.na(decided$is_urogynecologist)))
  testthat::expect_equal(decided$could_be_certified, c(FALSE, TRUE))
  testthat::expect_match(decided$reason[1], "Nobody on the list")
  testthat::expect_match(decided$reason[2], "speak against")
})

testthat::test_that("the registry's specialty can stop a match, not make one", {
  roster <- make_roster(list(1, "Ann", "Madeup", "Beth"))
  decide_with <- function(taxonomy_code) {
    surgeon <- make_surgeon(100, "ANN", "MADEUP", "BETH")
    surgeon$specialties <- tibble::tibble(npi = "100", taxonomy_code)
    decide_one(roster, surgeon)
  }
  testthat::expect_equal(decide_with("207V00000X")$decision, "Matched")
  testthat::expect_equal(decide_with(c("208600000X", "207VX0201X"))$decision,
                         "Matched")
  testthat::expect_equal(decide_with("2088F0040X")$decision, "Matched")
  as_urologist <- decide_with("208800000X")
  testthat::expect_equal(as_urologist$decision, "For review")
  testthat::expect_match(as_urologist$reason, "no OB/GYN specialty")
  # and it never changes the points
  testthat::expect_equal(as_urologist$points, decide_with("207V00000X")$points)
})

testthat::test_that("the specialty can't slip in as a clue", {
  surgeon <- make_surgeon(100, "ANN", "MADEUP")
  surgeon$facts$taxonomy_code <- "207VF0040X"
  testthat::expect_error(
    match_quietly(make_roster(list(1, "Ann", "Madeup")), surgeon), "outcome"
  )
})

testthat::test_that("everyone is judged by the general OB/GYN date", {
  # a date on or after the subspecialty date can't be the general one
  roster <- make_roster(list(1, "Ann", "Madeup"), list(2, "Beth", "Madeup"),
                        list(3, "Cleo", "Madeup"))
  roster$sub1startdate <- c("2010-12-01T00:00:00Z", "2017-06-01T00:00:00Z", NA)
  testthat::expect_equal(clean_board_list(roster, FALSE)$certified_year,
                         c(NA, 2010L, 2010L))
})

testthat::test_that("a degree that the surgeon's sources dispute is unknown", {
  surgeons <- combine_surgeon_clues(
    registry = list(
      names = make_surgeon(100, "ANN", "MADEUP")$names,
      places = make_surgeon(100, "ANN", "MADEUP")$places,
      facts = tibble::tibble(npi = "100", degree = "DO", name_suffix = NA,
                             npi_year = 2006L),
      specialties = tibble::tibble(npi = "100", taxonomy_code = "207V00000X")
    ),
    billing = list(
      names = make_surgeon(100, "ANN", "MADEUP")$names,
      places = make_surgeon(100, "ANN", "MADEUP")$places,
      facts = tibble::tibble(npi = "100", degree = "MD", name_suffix = NA)
    ),
    doctor_rows = tibble::tibble(Rndrng_NPI = "100", graduation_year = 2004L),
    surgeon_ids = "100", verbose = FALSE
  )
  testthat::expect_true(is.na(surgeons$facts$degree))
  testthat::expect_equal(surgeons$specialties$taxonomy_code, "207V00000X")
})
