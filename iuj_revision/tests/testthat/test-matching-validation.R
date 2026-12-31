# For R/28_matching_validation.R, from version 2 of NPI_MATCHING_PLAN.md.
# Every person, place and number is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)

make_volume <- function(first_services, last_services, groups,
                        npi = as.character(seq_along(groups))) {
  tibble::tibble(
    Rndrng_NPI = rep(npi, 2),
    puf_year = rep(c(2013L, 2023L), each = length(groups)),
    specialty_group = rep(groups, 2),
    n_services = c(first_services, last_services)
  )
}

# ---- the lowest and highest rise ----
testthat::test_that("all or none does not give the limits, each person does", {
  # Hall of Shame: version 1 counted all open cases, then none. Both showed
  # the same rise here, while the truth could be anywhere from -10 to 30
  volume_rows <- make_volume(c(20, 30, 10, 40), c(30, 10, 30, 30), c(
    "URPS (OB/GYN)", "General OB/GYN", "General OB/GYN", "Urology"
  ))
  open_ids <- c("2", "3")
  limits <- limit_rise(volume_rows, "1", open_ids, 2013, 2023, FALSE)
  rise_with <- function(certified_ids) {
    diff(share_by_year(regroup_surgeons(
      volume_rows, certified_ids, setdiff(c("1", "2", "3"), certified_ids)
    ), c(2013, 2023))$pct)
  }
  testthat::expect_equal(rise_with("1"), 10)
  testthat::expect_equal(rise_with(c("1", "2", "3")), 10)
  testthat::expect_equal(limits$lowest_rise, -10)
  testthat::expect_equal(limits$highest_rise, 30)
})

testthat::test_that("no assignment of the open cases falls outside", {
  set.seed(4)
  volume_rows <- make_volume(sample(0:60, 12), sample(0:60, 12), c(
    rep("URPS (OB/GYN)", 2), rep("General OB/GYN", 8), rep("Urology", 2)
  ))
  open_ids <- as.character(c(1, 4:9))
  limits <- limit_rise(volume_rows, "2", open_ids, 2013, 2023, FALSE)
  every_way <- purrr::map_dbl(0:(2^length(open_ids) - 1), function(way) {
    chosen <- open_ids[bitwAnd(way, 2^(seq_along(open_ids) - 1)) > 0]
    diff(share_by_year(regroup_surgeons(
      volume_rows, c("2", chosen), setdiff(as.character(1:10), c("2", chosen))
    ), c(2013, 2023))$pct)
  })
  testthat::expect_equal(limits$lowest_rise, min(every_way))
  testthat::expect_equal(limits$highest_rise, max(every_way))
})

testthat::test_that("a settled physician can't be open too", {
  volume_rows <- make_volume(c(20, 80), c(30, 70),
                             c("General OB/GYN", "Urology"))
  testthat::expect_error(limit_rise(volume_rows, "1", "1", 2013, 2023, FALSE),
                         "both settled and open")
  testthat::expect_error(
    limit_rise(volume_rows, character(), c("1", "1"), 2013, 2023, FALSE),
    "listed twice"
  )
})

testthat::test_that("the urology board's list is never changed", {
  volume_rows <- make_volume(c(50, 50, 50), c(50, 50, 50), c(
    "URPS (OB/GYN)", "URPS (urology)", "Urology"
  ))
  regrouped <- regroup_surgeons(volume_rows, c("3"), c("1", "2"))
  testthat::expect_equal(regrouped$specialty_group[1:3], c(
    "General OB/GYN", "URPS (urology)", "Urology"
  ))
})

# ---- old against new ----
make_board <- function(ids, certified, old_npi) {
  tibble::tibble(board_id = ids, is_urogynecologist = certified, old_npi)
}
made_decisions <- tibble::tibble(
  npi = as.character(1:6),
  decision = c("Matched", "Matched", "Matched", "For review", "Unresolved",
               "Unresolved"),
  board_id = c("a", "x", "c", "d", NA, NA), reason = NA_character_,
  is_urogynecologist = c(TRUE, TRUE, FALSE, NA, NA, NA),
  could_be_certified = c(TRUE, TRUE, FALSE, TRUE, FALSE, FALSE),
  needs_a_person = c(FALSE, FALSE, FALSE, TRUE, FALSE, FALSE)
)
made_matched <- list(board_list = make_board(
  c("a", "b", "c", "d", "x"), c(TRUE, FALSE, FALSE, TRUE, TRUE),
  c("1", "2", NA, "4", NA)
))
made_volume <- make_volume(rep(20, 6), rep(20, 6), c(
  "URPS (OB/GYN)", "General OB/GYN", "General OB/GYN", "URPS (OB/GYN)",
  "MIGS", "General OB/GYN"
))

testthat::test_that("each link is compared with the old one", {
  compared <- compare_links(made_matched, made_decisions, made_volume)
  testthat::expect_equal(compared$link_change, c(
    "Same person as before", "Another person than before", "New link",
    "Old link no longer accepted", "No link before or now",
    "No link before or now"
  ))
  testthat::expect_equal(compared$group_changes,
                         c(FALSE, TRUE, FALSE, FALSE, FALSE, FALSE))
  testthat::expect_equal(compared$new_group[4:6], open_names[c(1, 2, 2)])
  crossed <- cross_groups(compared)
  testthat::expect_equal(crossed$was_urogynecologist, c(1, 0, 1, 0))
  testthat::expect_equal(crossed$was_general_obgyn, c(1, 1, 0, 2))
})

testthat::test_that("open links are not treated as settled in the shares", {
  compared <- compare_links(made_matched, made_decisions, made_volume)
  shares <- compare_shares(made_volume, compared)
  # physician 4 is open and keeps the paper's group; physician 2 changes
  testthat::expect_equal(shares$pct[shares$year == 2023],
                         100 * c(2, 3) / 6)
})

testthat::test_that("services of fewer than 11 physicians stay hidden", {
  n <- 12
  npi <- as.character(1:(n + 3))
  compared <- tibble::tibble(
    npi, old_group = group_names[2],
    new_group = c(rep(group_names[1], n), rep(open_names[1], 3))
  )
  affected <- count_affected_services(
    make_volume(rep(20, n + 3), rep(30, n + 3), rep("General OB/GYN", n + 3)),
    compared
  )
  is_small <- stringr::str_detect(affected$change, "Open")
  testthat::expect_equal(affected$n_services[!is_small], c("240", "360"))
  testthat::expect_equal(affected$n_physicians[is_small], c("<11", "<11"))
  testthat::expect_equal(affected$n_services[is_small], c("hidden", "hidden"))
})

# ---- the sheets ----
make_pairs <- function() {
  board_list <- tibble::tibble(
    board_id = c("a", "b", "c"),
    board_name = c("Ann One", "Ann Two", "Beth Old"),
    board_city = "DENVER", board_state = "CO", board_degree = "MD",
    certified_year = c(2010L, 2011L, 2012L),
    is_urogynecologist = c(TRUE, FALSE, FALSE),
    old_npi = c(NA, NA, "200")
  )
  list(
    board_list = board_list,
    candidates = tibble::tibble(npi = "100", board_id = c("a", "b"),
                                points = c(9, 1)),
    surgeons = list(
      names = tibble::tibble(npi = c("100", "200", "300"),
                             first_name = c("ANN", "BETH", "CLEO"),
                             middle_name = NA_character_, last_name = "MADEUP"),
      places = tibble::tibble(npi = c("100", "200", "300"), city = "DENVER",
                              state = "CO"),
      facts = tibble::tibble(npi = c("100", "200", "300"), degree = "MD",
                             name_suffix = NA_character_,
                             graduation_year = 2004L, npi_year = 2006L)
    )
  )
}
make_sheets <- function() {
  make_check_sheets(make_pairs(), tibble::tibble(
    npi = c("100", "200", "300"), is_checked = TRUE
  ), seed = 1, verbose = FALSE)
}

testthat::test_that("the sheets hide what we decided and why", {
  sheets <- make_sheets()
  testthat::expect_false(any(stringr::str_detect(
    names(sheets$reviewer_1),
    "point|urogyn|subspecialty|board_id|decision|old|valid|calib|change"
  )))
  testthat::expect_true(all(is.na(sheets$reviewer_1$same_person)))
  # an old link without points is on the sheet, unmarked
  testthat::expect_true("Beth Old" %in% sheets$reviewer_1$listed_name)
  # someone with no candidate is still looked up
  testthat::expect_true("300" %in% sheets$reviewer_1$surgeon_npi)
  testthat::expect_setequal(
    paste(sheets$reviewer_1$case, sheets$reviewer_1$candidate),
    paste(sheets$reviewer_2$case, sheets$reviewer_2$candidate)
  )
})

fill_sheet <- function(sheets, right_ids, certificates) {
  known <- dplyr::left_join(sheets$reviewer_1, sheets$answer_key,
                            by = c("case", "candidate"))
  dplyr::mutate(
    sheets$reviewer_1,
    same_person = dplyr::case_when(
      is.na(known$board_id) ~ NA_character_,
      known$board_id %in% right_ids ~ "Yes", TRUE ~ "no"
    ),
    certificate_found = certificates[known$npi], source_used = "Board's site"
  )
}
right_certificates <- c(`100` = "Urogynecology", `200` = "none",
                        `300` = "none")

testthat::test_that("a half-filled sheet stops", {
  sheets <- make_sheets()
  testthat::expect_error(
    read_answers(sheets$reviewer_1, sheets$answer_key, "Sheet 1"),
    "yes, no or unclear"
  )
  filled <- fill_sheet(sheets, "a", right_certificates)
  testthat::expect_error(
    read_answers(dplyr::mutate(filled, source_used = NA), sheets$answer_key,
                 "Sheet 1"), "no source_used"
  )
  testthat::expect_error(
    read_answers(dplyr::mutate(filled, certificate_found = "yes"),
                 sheets$answer_key, "Sheet 1"), "certificate_found"
  )
})

settled_alike <- function(answers) {
  # both reviewers gave the same answers and nobody else looked
  join_reviewers(answers, answers) |>
    dplyr::mutate(same_person = .data$first_person,
                  certificate_found = .data$first_certificate)
}

testthat::test_that("one surgeon can't be two people", {
  sheets <- make_sheets()
  both <- read_answers(fill_sheet(sheets, c("a", "b"), right_certificates),
                       sheets$answer_key, "Sheet 1")
  testthat::expect_error(find_truth(settled_alike(both)),
                         "two candidates")
})

testthat::test_that("only people can say that someone isn't certified", {
  sheets <- make_sheets()
  answers <- read_answers(fill_sheet(sheets, "a", right_certificates),
                          sheets$answer_key, "Sheet 1")
  truth <- find_truth(settled_alike(answers))
  decisions <- tibble::tibble(
    npi = c("100", "200", "300", "400"), decision = "Unresolved",
    board_id = NA_character_, reason = "Nobody on the list has the name",
    is_urogynecologist = NA
  )
  settled <- apply_truth(decisions, truth, make_pairs()$board_list)
  testthat::expect_equal(settled$decision, c(
    "Matched", "Confirmed not certified", "Confirmed not certified",
    "Unresolved"
  ))
  testthat::expect_equal(settled$is_urogynecologist, c(TRUE, FALSE, FALSE, NA))
})

testthat::test_that("an unclear answer leaves the link open", {
  truth <- tibble::tibble(npi = "100", n_yes = 0L, any_unclear = TRUE,
                          true_id = NA_character_,
                          certificate_found = "unclear", is_known = FALSE)
  settled <- apply_truth(tibble::tibble(
    npi = "100", decision = "Matched", board_id = "a", reason = NA_character_,
    is_urogynecologist = TRUE
  ), truth, make_pairs()$board_list)
  testthat::expect_equal(settled$decision, "Unresolved")
  testthat::expect_true(is.na(settled$is_urogynecologist))
})

testthat::test_that("an unclear candidate is not the same as nobody", {
  sheets <- make_sheets()
  unsure <- fill_sheet(sheets, character(), right_certificates) |>
    dplyr::mutate(same_person = ifelse(
      .data$surgeon_npi == "100" & .data$candidate == "A", "unclear",
      .data$same_person
    ))
  answers <- read_answers(unsure, sheets$answer_key, "Sheet 1")
  truth <- find_truth(settled_alike(answers))
  testthat::expect_equal(truth$is_known[match(c("100", "200"), truth$npi)],
                         c(FALSE, TRUE))
})

# ---- the score ----
make_scored <- function(n = 300, n_wrong = 0, n_unclear = 0, n_changed = 0) {
  npi <- as.character(seq_len(n + n_changed))
  is_changed <- seq_along(npi) > n
  list(
    cases = tibble::tibble(
      npi, board_id = npi, decision = "Matched",
      link_change = ifelse(is_changed, "Another person than before",
                           "Same person as before"),
      is_validation = !is_changed,
      new_group = rep(group_names, length.out = length(npi))
    ),
    truth = tibble::tibble(
      npi, true_id = ifelse(seq_along(npi) <= n_wrong, NA, npi),
      is_known = !(seq_along(npi) > n_wrong &
                     seq_along(npi) <= n_wrong + n_unclear),
      certificate_found = rep(c("urogynecology", "general only"),
                              length.out = length(npi))
    ),
    # the old links for changed surgeons pointed to someone else
    old_pairs = tibble::tibble(npi, board_id = ifelse(is_changed, "z", npi))
  )
}
score <- function(made) {
  score_matching(made$cases, made$truth, made$old_pairs, FALSE)
}

testthat::test_that("the exact limits are the review's", {
  highest <- function(n) score(make_scored(n))$precision$highest_wrong_pct[1]
  testthat::expect_equal(round(highest(100), 1), 3.0)
  testthat::expect_equal(round(highest(300), 1), 1.0)
  testthat::expect_equal(round(highest(600), 1), 0.5)
  testthat::expect_equal(round(highest(1000), 1), 0.3)
})

testthat::test_that("one wrong link fails, however many are right", {
  # Hall of Shame: the first plan let a bigger sample make up for an error
  meets <- function(...) score(make_scored(...))$standard$meets_standard
  testthat::expect_true(meets(300))
  testthat::expect_true(meets(360))
  testthat::expect_false(meets(299))
  testthat::expect_false(meets(360, 1))
  testthat::expect_false(meets(5000, 1))
  # 60 of 360 may stay unsettled, and not one more
  testthat::expect_true(meets(360, 0, 60))
  testthat::expect_false(meets(360, 0, 61))
})

testthat::test_that("unclear answers are shown both ways", {
  precision <- score(make_scored(300, 0, 3))$precision
  testthat::expect_equal(precision$n_wrong[1:2], c(0, 3))
  testthat::expect_equal(precision$n_checked[1:2], c(297, 300))
})

testthat::test_that("the old matching is judged on its changed links too", {
  precision <- score(make_scored(300, 0, 0, 100))$precision
  old_row <- dplyr::filter(precision, .data$links == "Old matching, weighted")
  testthat::expect_equal(old_row$precision_pct, 75)
  testthat::expect_equal(old_row$n_wrong, 100)
})

testthat::test_that("the reading never asks what happens to the rise", {
  # Hall of Shame: version 1 kept the old numbers if the rise barely moved
  testthat::expect_false(exists("read_matching"))
  testthat::expect_false(any(stringr::str_detect(
    names(formals(score_matching)), "rise|volume|share"
  )))
})

# ---- difficult wrong pairs ----
testthat::test_that("people who share a name are compared, each name once", {
  board_list <- tibble::tibble(
    board_id = as.character(1:5), first_key = "ANN",
    last_key = c("A", "A", "B", "B", "B"), n_same_name = c(2, 2, 3, 3, 3),
    middle_key = NA_character_, board_state = c("CO", "CO", "CO", "NY", "TX"),
    board_city = "X", board_degree = "MD", certified_year = 2010L
  )
  rates <- measure_namesakes(board_list)
  testthat::expect_equal(rates$pct_agree[rates$clue == "State"], 50)
  testthat::expect_equal(rates$n_names[rates$clue == "State"], 2)
})

# ---- freeze ----
testthat::test_that("a checksum is right and a changed file is noticed", {
  file_path <- tempfile("frozen file ")
  writeLines("abc", file_path)
  before <- describe_files(file_path, "Test")
  testthat::expect_equal(
    before$sha256,
    "edeaaff3f1774ad2888673770c6d64097e391bc362d7d6fb34982ddf0efd18cb"
  )
  testthat::expect_true(stop_if_changed(before, describe_files(file_path,
                                                               "Test"), FALSE))
  writeLines("abd", file_path)
  testthat::expect_error(
    stop_if_changed(before, describe_files(file_path, "Test"), FALSE),
    "Changed since it was frozen"
  )
  testthat::expect_error(describe_files("no_such_file", "Test"), "Not found")
})
