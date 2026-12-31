# Who opted out of Medicare, and when? Every doctor here is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)

# one row per listing: list month, NPI, start, end
toy_listings <- tibble::tribble(
  ~list_month, ~npi, ~starts, ~ends,
  "2023-04", "1000000001", "03/10/2015", "03/10/2025", # stays listed
  "2023-05", "1000000001", "03/10/2015", "03/10/2025",
  "2023-06", "1000000001", "03/10/2015", "03/10/2025",
  "2023-04", "1000000002", "07/01/2019", "07/01/2023", # leaves the list
  "2023-04", "1000000003", "01/01/2018", "01/01/2024", # leaves, comes back
  "2023-06", "1000000003", "06/20/2023", "06/20/2025",
  "2023-05", "1000000004", "05/02/2023", "05/02/2025", # new in May
  "2023-06", "1000000004", "05/02/2023", "05/02/2025",
  "2023-04", "1000000005", "02/01/2017", "02/01/2019", # ran out, still shown
  "2023-05", "1000000005", "02/01/2017", "02/01/2019",
  "2023-06", "1000000005", "02/01/2017", "02/01/2019",
  "2023-06", "1000000006", "02/01/2024", "02/01/2026"  # starts too late
)

write_lists <- function(listings, folder = tempfile("lists")) {
  dir.create(folder)
  listings |>
    dplyr::group_split(.data$list_month) |>
    purrr::walk(function(one_list) {
      readr::write_csv(
        dplyr::transmute(one_list, `First Name` = "Madeup", .data$npi,
                         `Optout Effective Date` = .data$starts,
                         `Optout End Date` = .data$ends),
        file.path(folder, paste0("optout_", one_list$list_month[1], ".csv"))
      )
    })
  folder
}
toy_npis <- c(paste0("100000000", 1:7))
look_up <- function(listings = toy_listings, npis = toy_npis, ...) {
  find_medicare_optouts(npis, write_lists(listings), ..., verbose = FALSE)
}

testthat::test_that("each doctor gets the right answer and the right dates", {
  answers <- look_up()
  testthat::expect_equal(answers$npi, toy_npis)
  testthat::expect_equal(answers$optout_status, c(
    "Still opted out", "Opted out, since ended",
    "Opted out again after leaving", "Still opted out",
    "Opted out, since ended", "Still opted out",
    "Not on any list"
  ))
  testthat::expect_equal(answers$first_opted_out_on, as.Date(c(
    "2015-03-10", "2019-07-01", "2018-01-01", "2023-05-02", "2017-02-01",
    "2024-02-01", NA
  )))
  testthat::expect_equal(answers$n_periods, c(1L, 1L, 2L, 1L, 1L, 1L, 0L))
  # gone from the May list, so the opt-out ended by May 1
  testthat::expect_equal(answers$ended_by[2], as.Date("2023-05-01"))
  testthat::expect_true(all(is.na(answers$ended_by[c(1, 3, 4, 6, 7)])))
})

testthat::test_that("the study window counts only opt-outs that touch it", {
  answers <- look_up()
  testthat::expect_equal(answers$opted_out_in_window,
                         c(TRUE, TRUE, TRUE, TRUE, FALSE, FALSE, FALSE))
  earlier <- look_up(window_start = as.Date("2018-06-01"),
                     window_end = as.Date("2018-12-31"))
  testthat::expect_equal(which(earlier$opted_out_in_window), c(1L, 3L, 5L))
})

testthat::test_that("Hall of Shame: a doctor who came back is not one spell", {
  # the first affidavit's end date runs past the second one's start
  answers <- look_up(npis = "1000000003")
  testthat::expect_equal(answers$n_periods, 2L)
  testthat::expect_equal(answers$latest_opted_out_on, as.Date("2023-06-20"))
})

testthat::test_that("Hall of Shame: the weeks between two opt-outs", {
  # an early version called every returning doctor opted out in any window
  between <- look_up(npis = "1000000003", window_start = as.Date("2023-05-15"),
                     window_end = as.Date("2023-06-01"))
  testthat::expect_equal(between$n_periods, 2L)
  testthat::expect_false(between$opted_out_in_window)
})

testthat::test_that("doctors who are on no list come back quietly", {
  testthat::expect_no_warning(
    answers <- look_up(npis = c("1000000007", "1000000008"))
  )
  testthat::expect_equal(answers$optout_status, rep("Not on any list", 2))
  testthat::expect_false(any(answers$opted_out_in_window))
  testthat::expect_s3_class(answers$first_opted_out_on, "Date")
})

testthat::test_that("a new affidavit right after the old one is one spell", {
  renewed <- tibble::tribble(
    ~list_month, ~npi, ~starts, ~ends,
    "2023-04", "1000000001", "04/01/2021", "04/01/2023",
    "2023-05", "1000000001", "04/02/2023", "04/02/2025"
  )
  answers <- look_up(renewed, "1000000001")
  testthat::expect_equal(answers$n_periods, 1L)
  testthat::expect_equal(answers$first_opted_out_on, as.Date("2021-04-01"))
  testthat::expect_equal(answers$optout_status, "Still opted out")
})

testthat::test_that("Hall of Shame: an expired affidavit is not current", {
  answers <- look_up(npis = "1000000005")
  testthat::expect_equal(answers$ended_by, as.Date("2019-02-01"))
  testthat::expect_false(answers$opted_out_in_window)
})

testthat::test_that("Hall of Shame: repeated and unusable NPIs", {
  folder <- tempfile("shame")
  dir.create(folder)
  file.copy(testthat::test_path("fixtures",
                                "optout_unclear_npis_hall_of_shame.csv"),
            file.path(folder, "optout_2023-04.csv"))
  testthat::expect_error(
    find_medicare_optouts("1000000001", folder, verbose = FALSE),
    "2 of 5 rows have no usable NPI"
  )
  one_list <- read_optout_list(file.path(folder, "optout_2023-04.csv"),
                               as.Date("2023-04-01"), max_unusable_pct = 50,
                               verbose = FALSE)
  # the doubled row counts once and 1000000002.0 is read as the number it is
  testthat::expect_equal(one_list$npi, c("1000000001", "1000000002"))
})

testthat::test_that("doctors without a usable NPI are not called absent", {
  answers <- look_up(npis = c("1000000001", NA, "12", "1000000001"))
  testthat::expect_equal(answers$optout_status[2:3],
                         rep("No usable NPI", 2))
  testthat::expect_true(all(is.na(answers$opted_out_in_window[2:3])))
  # one row for each doctor given, in the same order, repeats included
  testthat::expect_equal(nrow(answers), 4L)
  testthat::expect_equal(answers[1, -1], answers[4, -1])
  testthat::expect_equal(look_up(npis = 1000000001)$n_periods, 1L)
})

testthat::test_that("the list's month comes from its name, in any style", {
  testthat::expect_equal(
    find_list_months(c("optout_2023-04.csv", "OptOut_April2024.csv",
                       "OptOut_List_May2024.csv", "OptOut_January2026.csv")),
    as.Date(c("2023-04-01", "2024-04-01", "2024-05-01", "2026-01-01"))
  )
})

testthat::test_that("Hall of Shame: Medicare's names without a year stop", {
  # Medicare named both the 2024 and 2025 lists Opt_Out_List_October.csv
  testthat::expect_error(find_list_months("Opt_Out_List_October.csv"),
                         "optout_YYYY-MM.csv")
  testthat::expect_error(
    find_list_months(c("optout_2024-05.csv", "OptOut_List_May2024.csv")),
    "Two files for 2024-05"
  )
})

testthat::test_that("Hall of Shame: a web page saved as a list stops", {
  folder <- tempfile("page")
  dir.create(folder)
  file.copy(
    testthat::test_path("fixtures",
                        "optout_page_instead_of_list_hall_of_shame.csv"),
    file.path(folder, "optout_2023-04.csv")
  )
  testthat::expect_error(
    find_medicare_optouts("1000000001", folder, verbose = FALSE),
    "optout_2023-04.csv lacks"
  )
})

testthat::test_that("Hall of Shame: a cut-off list is not a mass return", {
  full_list <- tibble::tibble(npi = as.character(1000000000 + 1:400),
                              starts = "01/01/2020", ends = "01/01/2026")
  listings <- dplyr::bind_rows(
    dplyr::mutate(full_list, list_month = "2023-04"),
    dplyr::mutate(full_list[1:200, ], list_month = "2023-05")
  )
  testthat::expect_error(look_up(listings), "50% smaller than the list before")
})

testthat::test_that("dates in either style are read and odd ones stop", {
  testthat::expect_equal(
    read_optout_dates(c("01/30/1998", "2024-05-01", "", NA), "the list"),
    as.Date(c("1998-01-30", "2024-05-01", NA, NA))
  )
  testthat::expect_error(read_optout_dates(c("30/01/1998", "x"), "the list"),
                         "2 dates in the list")
})

testthat::test_that("bad arguments and an empty folder stop clearly", {
  folder <- write_lists(toy_listings)
  testthat::expect_error(find_medicare_optouts(character(0), folder), "NPI")
  testthat::expect_error(
    find_medicare_optouts(toy_npis, tempdir(check = TRUE) |>
                            file.path("nowhere")), "No opt-out lists"
  )
  testthat::expect_error(
    find_medicare_optouts(toy_npis, folder, as.Date("2023-12-31"),
                          as.Date("2022-01-01")), "window"
  )
  testthat::expect_error(find_medicare_optouts(toy_npis, folder,
                                               verbose = "yes"))
})

testthat::test_that("properties: order and extra lists don't change answers", {
  set.seed(57288)
  made_up <- tibble::tibble(
    npi = as.character(1000000000 + 1:300),
    start_on = as.Date("2014-01-01") + sample.int(3000, 300),
    first_list = sample.int(6, 300, replace = TRUE),
    n_lists = sample.int(6, 300, replace = TRUE)
  )
  listings <- tidyr::expand_grid(made_up, position = 1:6) |>
    dplyr::filter(.data$position >= .data$first_list,
                  .data$position < .data$first_list + .data$n_lists) |>
    dplyr::transmute(list_month = sprintf("2023-%02d", .data$position + 3),
                     .data$npi, starts = format(.data$start_on, "%m/%d/%Y"),
                     ends = "01/01/2030")
  tidy_listings <- listings |>
    dplyr::mutate(list_month = as.Date(paste0(.data$list_month, "-01")),
                  start_on = as.Date(.data$starts, "%m/%d/%Y"),
                  end_on = as.Date("2030-01-01"))
  periods <- build_optout_periods(tidy_listings,
                                  sort(unique(tidy_listings$list_month)))
  shuffled <- build_optout_periods(
    dplyr::slice_sample(tidy_listings, prop = 1),
    sort(unique(tidy_listings$list_month))
  )
  testthat::expect_equal(periods, shuffled)
  testthat::expect_false(any(duplicated(periods$npi)))
  # still open exactly when the doctor is on the last list
  on_last <- unique(listings$npi[listings$list_month == "2023-09"])
  testthat::expect_setequal(periods$npi[is.na(periods$ended_by)], on_last)
})

testthat::test_that("the log names every input and no doctor", {
  logged <- testthat::capture_messages(
    find_medicare_optouts(toy_npis, write_lists(toy_listings),
                          verbose = TRUE)
  ) |> paste(collapse = "\n")
  testthat::expect_match(logged, "2023-04 to 2023-06")
  testthat::expect_match(logged, "ended before 2023-04 can't be seen")
  testthat::expect_no_match(logged, "10000000")
})

write_addresses <- function(list_month, url) {
  address_file <- tempfile(fileext = ".csv")
  readr::write_csv(tibble::tibble(list_month = list_month, url = url),
                   address_file)
  address_file
}

testthat::test_that("the lists are downloaded from the saved addresses", {
  source_folder <- write_lists(toy_listings)
  address <- function(month) {
    paste0("file://", source_folder, "/optout_", month, ".csv")
  }
  address_file <- write_addresses(c("2023-06", "2023-05"),
                                  address(c("2023-06", "2023-05")))
  download_folder <- tempfile("downloaded")
  saved <- download_optout_lists(download_folder, address_file, "file://",
                                 verbose = FALSE)
  testthat::expect_equal(basename(saved),
                         c("optout_2023-05.csv", "optout_2023-06.csv"))
  testthat::expect_equal(
    find_medicare_optouts("1000000004", download_folder,
                          verbose = FALSE)$optout_status,
    "Still opted out"
  )
  # a second run keeps what is there
  file.remove(file.path(source_folder, "optout_2023-05.csv"))
  testthat::expect_equal(
    download_optout_lists(download_folder, address_file, "file://",
                          verbose = FALSE),
    saved
  )
  # an address that is not Medicare's is refused
  testthat::expect_error(
    download_optout_lists(tempfile(), address_file, "https://data.cms.gov/",
                          verbose = FALSE), "not on"
  )
  # two addresses for one month are refused
  testthat::expect_error(
    download_optout_lists(
      tempfile(), write_addresses(c("2023-05", "2023-05"),
                                  address(c("2023-05", "2023-06"))),
      "file://", verbose = FALSE
    ), "its own month"
  )
})

testthat::test_that("Hall of Shame: one dead address doesn't end the run", {
  # December 31, 2026: the run on the Mac ended because Medicare's catalog no
  # longer had an entry with the name the code looked for
  source_folder <- write_lists(toy_listings)
  page <- testthat::test_path("fixtures",
                              "optout_page_instead_of_list_hall_of_shame.csv")
  address_file <- write_addresses(
    c("2023-05", "2023-06", "2023-07"),
    paste0("file://", c(file.path(source_folder, "optout_2023-05.csv"),
                        "/no/such/list.csv", normalizePath(page)))
  )
  download_folder <- tempfile("downloaded")
  logged <- testthat::capture_messages(
    saved <- download_optout_lists(download_folder, address_file, "file://",
                                   most_missing = 2, verbose = TRUE)
  ) |> paste(collapse = "\n")
  testthat::expect_equal(basename(saved), "optout_2023-05.csv")
  testthat::expect_equal(list.files(download_folder), "optout_2023-05.csv")
  testthat::expect_match(logged, "No list for: 2023-06, 2023-07")
  # too many, or the first one, and it stops
  testthat::expect_error(
    download_optout_lists(tempfile(), address_file, "file://",
                          most_missing = 1, verbose = FALSE), "Stop"
  )
  testthat::expect_error(
    download_optout_lists(
      tempfile(), write_addresses(
        c("2023-04", "2023-05"),
        paste0("file://", c("/no/such/list.csv",
                            file.path(source_folder, "optout_2023-05.csv")))
      ), "file://", verbose = FALSE
    ), "first"
  )
})

testthat::test_that("the saved addresses are Medicare's, one for each month", {
  addresses <- readr::read_csv(
    testthat::test_path("..", "..", "inputs", "optout_list_addresses.csv"),
    show_col_types = FALSE, col_types = "cc"
  )
  months <- as.Date(paste0(addresses$list_month, "-01"))
  testthat::expect_equal(
    months, seq(as.Date("2023-04-01"), as.Date("2026-03-01"), by = "month")
  )
  testthat::expect_true(all(stringr::str_starts(
    addresses$url, "https://data\\.cms\\.gov/sites/default/files/20"
  )))
  testthat::expect_true(all(stringr::str_detect(
    addresses$url, format(months, "%B")
  )))
  testthat::expect_false(any(duplicated(addresses$url)))
})

testthat::test_that("the group table hides small counts", {
  people <- tibble::tibble(
    practice_status = factor(rep(status_levels[c(4, 2)], c(57, 232)),
                             levels = status_levels),
    opted_out_in_window = c(rep(c(TRUE, FALSE), c(20, 37)),
                            rep(c(TRUE, FALSE), c(3, 229))),
    n_periods = c(rep(1:0, c(22, 35)), rep(1:0, c(3, 229)))
  )
  group_table <- summarise_optouts(people)
  testthat::expect_equal(group_table$n_opted_out_in_window, c("<11", "20"))
  testthat::expect_equal(group_table$n_group, c("232", "57"))
  testthat::expect_equal(group_table$pct_opted_out_in_window,
                         c("hidden", "35.1"))
  nearly_all <- dplyr::filter(people, .data$opted_out_in_window) |>
    dplyr::bind_rows(people[21, ])
  testthat::expect_true("hidden" %in%
                          summarise_optouts(nearly_all)$n_opted_out_in_window)
})
