# Written before R/41_fastlink_check.R, from FASTLINK_PLAN.md.
# Every person, place and number is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-4].*\\.R$", full.names = TRUE), source)
testthat::skip_if_not_installed("fastLink")
short_names <- readr::read_csv(
  testthat::test_path("..", "..", "inputs", "common_short_names.csv"),
  col_types = readr::cols(.default = "c")
)

# ---- a made-up board list and its surgeons ----
make_people <- function(n_people, seed = 1) {
  set.seed(seed)
  spell <- function(n_words, n_letters) {
    purrr::map_chr(seq_len(n_words), function(one) {
      paste(sample(LETTERS, n_letters, TRUE), collapse = "")
    })
  }
  surnames <- spell(220, 6)
  first_names <- spell(60, 5)
  tibble::tibble(
    board_id = paste0("B", seq_len(n_people)),
    first_key = sample(first_names, n_people, TRUE),
    middle_key = sample(c(LETTERS, NA), n_people, TRUE),
    last_key = sample(surnames, n_people, TRUE), last_words = .data$last_key,
    board_city = sample(spell(200, 5), n_people, TRUE),
    board_state = sample(datasets::state.abb, n_people, TRUE),
    certified_year = sample(1980:2015, n_people, TRUE),
    is_urogynecologist = stats::runif(n_people) < 0.1,
    old_npi = NA_character_
  )
}
make_matched <- function(n_people = 4000, n_linked = 400, n_unlisted = 60,
                         seed = 1) {
  board_list <- make_people(n_people, seed)
  linked <- seq_len(n_linked)
  unlisted <- make_people(n_unlisted, seed + 1)
  people <- dplyr::bind_rows(board_list[linked, ], unlisted)
  people$npi <- as.character(1000 + seq_len(nrow(people)))
  board_list$old_npi[linked] <- people$npi[linked]
  keep_state <- stats::runif(nrow(people)) < 0.9
  keep_city <- keep_state & stats::runif(nrow(people)) < 0.6
  list(
    board_list = board_list,
    surgeons = list(
      names = dplyr::transmute(people, .data$npi, first_name = .data$first_key,
                               middle_name = .data$middle_key,
                               last_name = .data$last_key, is_former = FALSE),
      places = dplyr::transmute(
        people, .data$npi, city = ifelse(keep_city, .data$board_city, "ELSE"),
        state = ifelse(keep_state, .data$board_state, "ZZ")
      ),
      facts = dplyr::transmute(
        people, .data$npi,
        graduation_year = .data$certified_year - sample(5:9, nrow(people), TRUE)
      )
    )
  )
}
matched <- make_matched()
no_volume <- NULL
run_quietly <- function(any_matched, ...) {
  suppressMessages(estimate_link_errors(any_matched, short_names,
                                        verbose = FALSE, ...))
}

# ---- comparing pairs ----
testthat::test_that("pairs share a surname and carry the four clues", {
  pairs <- pair_by_surname(matched, short_names)
  testthat::expect_setequal(clue_columns,
                            intersect(clue_columns, names(pairs)))
  testthat::expect_equal(anyDuplicated(pairs[c("npi", "board_id")]), 0L)
  same <- pairs[paste(pairs$npi, pairs$board_id) %in%
                  paste(matched$board_list$old_npi,
                        matched$board_list$board_id), ]
  testthat::expect_equal(nrow(same), 400)
  testthat::expect_true(all(same$first_clue == 2))
  testthat::expect_true(all(same$timing_clue == 2))
})

testthat::test_that("the best of several names and places counts", {
  # Hall of Shame: a surgeon who married or moved must not look like a wrong
  # link only because another of their names or states is on the list
  one <- matched
  one$surgeons$names <- dplyr::bind_rows(
    tibble::tibble(npi = "1001", first_name = "ZZZZZ", middle_name = "Q",
                   last_name = "NEWNAME", is_former = FALSE),
    dplyr::filter(one$surgeons$names, .data$npi == "1001")
  )
  one$surgeons$places <- dplyr::bind_rows(
    tibble::tibble(npi = "1001", city = "ELSE", state = "ZZ"),
    tibble::tibble(npi = "1001", city = one$board_list$board_city[1],
                   state = one$board_list$board_state[1])
  )
  one$surgeons$facts <- dplyr::filter(one$surgeons$facts, .data$npi == "1001")
  pairs <- pair_by_surname(one, short_names)
  own <- pairs[pairs$board_id == "B1", ]
  testthat::expect_equal(own$first_clue, 2)
  testthat::expect_equal(own$place_clue, 2)
})

testthat::test_that("short first names and missing facts are understood", {
  one <- list(
    board_list = tibble::tibble(
      board_id = c("1", "2", "3"), first_key = c("ABIGAIL", "ANN", "ZOE"),
      middle_key = NA_character_, last_key = "MADEUP", last_words = "MADEUP",
      board_city = c("RENO", NA, "RENO"), board_state = c("NV", NA, "CO"),
      certified_year = c(2010L, NA, 1990L), is_urogynecologist = FALSE,
      old_npi = NA_character_
    ),
    surgeons = list(
      names = tibble::tibble(npi = "9", first_name = "Abby",
                             middle_name = NA_character_, last_name = "Madeup",
                             is_former = FALSE),
      places = tibble::tibble(npi = "9", city = "Elko", state = "NV"),
      facts = tibble::tibble(npi = "9", graduation_year = 2004L)
    )
  )
  pairs <- dplyr::arrange(pair_by_surname(one, short_names), .data$board_id)
  testthat::expect_equal(pairs$first_clue, c(2, 1, 0))
  testthat::expect_equal(pairs$place_clue, c(1, NA, 0))
  testthat::expect_equal(pairs$timing_clue, c(2, NA, 0))
  testthat::expect_true(all(is.na(pairs$middle_clue)))
})

testthat::test_that("nothing the study measures can be a clue", {
  leaky <- matched
  leaky$surgeons$facts$n_services <- 20
  testthat::expect_error(run_quietly(leaky), "outcome")
})

testthat::test_that("a level that breaks fastLink's order is merged safely", {
  # Hall of Shame: people who share only a first letter were once merged with
  # people who share the whole first name
  rates <- tibble::tibble(
    clue = rep(c("first_clue", "place_clue"), each = 3), level = rep(0:2, 2),
    pct_right = c(5, 1, 94, 10, 35, 55), pct_wrong = c(80, 18, 2, 70, 20, 10)
  )
  testthat::expect_equal(find_forced_clue(rates), "first_clue")
  testthat::expect_equal(two_levels(c(0, 1, 2, NA), "first_clue"),
                         c(0, 0, 2, NA))
  testthat::expect_equal(two_levels(c(0, 1, 2, NA), "place_clue"),
                         c(0, 2, 2, NA))
})

# ---- the chances ----
testthat::test_that("a surgeon's chances never add up to more than 1", {
  chances <- share_one_surgeon(tibble::tibble(
    npi = c("1", "1", "2"), board_id = c("a", "b", "c"),
    pair_chance = c(0.99, 0.99, 0.5)
  ))
  testthat::expect_equal(chances$chance, c(99 / 199, 99 / 199, 0.5))
  totals <- dplyr::summarise(chances, total = sum(.data$chance), .by = "npi")
  testthat::expect_true(all(totals$total <= 1))
})

testthat::test_that("right links are believed and wrong ones are counted", {
  right <- run_quietly(matched)$links
  main <- right[right$version == "Main" & right$surgeon_group == "All", ]
  testthat::expect_equal(main$n_links, 400)
  testthat::expect_lt(main$pct_expected_wrong, 4)

  # Hall of Shame: 40 links swapped to another person with the same surname
  spoiled <- matched
  set.seed(5)
  listed <- spoiled$board_list
  moved <- 0
  for (from in seq_len(400)) {
    if (moved == 40) break
    to <- which(listed$last_key == listed$last_key[from] &
                  is.na(listed$old_npi) &
                  listed$first_key != listed$first_key[from])[1]
    if (is.na(to)) next
    listed$old_npi[to] <- listed$old_npi[from]
    listed$old_npi[from] <- NA
    moved <- moved + 1
  }
  spoiled$board_list <- listed
  wrong <- run_quietly(spoiled)$links
  wrong_main <- wrong[wrong$version == "Main" &
                        wrong$surgeon_group == "All", ]
  testthat::expect_equal(wrong_main$n_links, 400)
  testthat::expect_lt(abs(wrong_main$pct_expected_wrong - 10), 4)
})

testthat::test_that("a link with no shared surname is counted apart", {
  odd <- matched
  odd$surgeons$names$last_name[1:12] <- "NOBODYELSE"
  links <- run_quietly(odd)$links
  main <- links[links$version == "Main" & links$surgeon_group == "All", ]
  testthat::expect_equal(main$n_not_judged, "12")
  testthat::expect_equal(main$n_links, 388)
})

testthat::test_that("the four versions are all there and agree", {
  links <- run_quietly(matched)$links
  testthat::expect_setequal(unique(links$version), names(link_versions))
  all_rows <- links[links$surgeon_group == "All", ]
  testthat::expect_lt(diff(range(all_rows$pct_expected_wrong)), 8)
})

testthat::test_that("the answer is the same each time", {
  testthat::expect_equal(run_quietly(matched), run_quietly(matched))
})

# ---- the rise ----
make_volume <- function(any_matched) {
  tidyr::expand_grid(npi = any_matched$surgeons$facts$npi,
                     puf_year = c(2013L, 2023L)) |>
    dplyr::left_join(dplyr::select(any_matched$board_list, npi = "old_npi",
                                   "is_urogynecologist"), by = "npi") |>
    dplyr::transmute(
      Rndrng_NPI = .data$npi, .data$puf_year,
      n_services = ifelse(.data$puf_year == 2023 &
                            .data$is_urogynecologist %in% TRUE, 30, 15),
      specialty_group = ifelse(.data$is_urogynecologist %in% TRUE,
                               "URPS (OB/GYN)", "General OB/GYN")
    ) |>
    dplyr::bind_rows(tibble::tibble(
      Rndrng_NPI = "5", puf_year = c(2013L, 2023L), n_services = 100,
      specialty_group = "Urology"
    ))
}

testthat::test_that("the rise is drawn from the chances and stays close", {
  volume_rows <- make_volume(matched)
  as_paper <- diff(share_by_year(volume_rows, c(2013, 2023))$pct)
  rise <- run_quietly(matched, volume_rows = volume_rows, n_draws = 300)$rise
  main <- rise[rise$version == "Main", ]
  testthat::expect_equal(main$rise_as_linked, as_paper)
  testthat::expect_true(main$low <= main$median && main$median <= main$high)
  testthat::expect_lt(abs(main$median - as_paper), 1.5)
})

testthat::test_that("certain links give back the study's own rise", {
  volume_rows <- make_volume(matched)
  certain <- matched$board_list |>
    dplyr::filter(!is.na(.data$old_npi)) |>
    dplyr::transmute(npi = .data$old_npi, .data$board_id,
                     .data$is_urogynecologist, chance = 1)
  rise <- draw_rise(certain, matched$surgeons$facts$npi, volume_rows, 50)
  testthat::expect_equal(rise$low, rise$rise_as_linked)
  testthat::expect_equal(rise$high, rise$rise_as_linked)
})

# ---- links that people judged ----
testthat::test_that("confirmed links are compared, without their names", {
  judged <- matched$board_list |>
    dplyr::filter(!is.na(.data$old_npi)) |>
    dplyr::slice(1:30) |>
    dplyr::transmute(npi = .data$old_npi, .data$board_id,
                     identity_outcome = "confirmed")
  checked <- run_quietly(matched, judged = judged)$judged
  main <- checked[checked$version == "Main", ]
  testthat::expect_equal(main$n_pairs, "30")
  testthat::expect_gt(main$median_chance, 0.9)
})

testthat::test_that("small counts are hidden and no number of a doctor shows", {
  tables <- run_quietly(matched, volume_rows = make_volume(matched),
                        n_draws = 50)
  shown <- unlist(purrr::map(tables, function(table_rows) {
    unlist(dplyr::mutate(table_rows,
                         dplyr::across(dplyr::everything(), as.character)))
  }))
  testthat::expect_false(any(shown %in% matched$surgeons$facts$npi))
  counts <- suppressWarnings(as.numeric(unlist(
    dplyr::select(tables$links, dplyr::starts_with("n_"))
  )))
  testthat::expect_false(any(counts %in% 1:10))
})

testthat::test_that("the run reads the saved match and writes only totals", {
  work_folder <- withr::local_tempdir()
  tables_folder <- withr::local_tempdir()
  saveRDS(list(matched = matched, cases = NULL),
          file.path(work_folder, "matched.rds"))
  before <- tools::md5sum(file.path(work_folder, "matched.rds"))
  suppressMessages(run_fastlink_check(
    private_folder = work_folder, volume_rows = make_volume(matched),
    tables_folder = tables_folder, n_draws = 50,
    short_names = testthat::test_path("..", "..", "inputs",
                                      "common_short_names.csv"),
    verbose = FALSE
  ))
  testthat::expect_setequal(list.files(tables_folder),
                            c("links.csv", "changes.csv", "rise.csv",
                              "clues.csv"))
  testthat::expect_equal(tools::md5sum(file.path(work_folder, "matched.rds")),
                         before)
  testthat::expect_error(
    suppressMessages(run_fastlink_check(withr::local_tempdir(), NULL,
                                        tables_folder)), "matching run"
  )
})
