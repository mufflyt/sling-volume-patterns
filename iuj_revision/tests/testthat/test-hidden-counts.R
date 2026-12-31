# HIDDEN_COUNTS_PLAN.md. Written before the code. Every count, payment and
# doctor is made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-3].*\\.R$", full.names = TRUE), source)
study_repo <- Sys.getenv("SLING_REPO")

cell <- function(specialty, count, payment, data_year = 2012,
                 service_type = "2", modifier = NA_character_) {
  tibble::tibble(
    HCPCS_CD = "57288", HCPCS_INITIAL_MODIFIER_CD = modifier,
    PROVIDER_SPEC_CD = specialty, TYPE_OF_SERVICE_CD = service_type,
    HCPCS_SECOND_MODIFIER_CD = NA_character_,
    SUBMITTED_SERVICE_CNT = as.character(count),
    NCH_PAYMENT_AMT = as.character(payment),
    year = as.integer(data_year), n_services = as.numeric(count)
  )
}

# ---- Check 1: payments ----
testthat::test_that("a hidden count is its payment over the shown average", {
  estimated <- estimate_hidden_counts(dplyr::bind_rows(
    cell("34", 20, 10000), cell("34", 30, 15000), cell("34", NA, 2000),
    # OB/GYNs are paid another average, so the groups must not mix
    cell("16", 10 + 10, 20000), cell("98", NA, 3000)
  ), verbose = FALSE)
  hidden <- estimated[estimated$is_hidden, ]
  testthat::expect_equal(hidden$specialty, c("Urology", "OB/GYN"))
  testthat::expect_equal(hidden$estimated_services, c(4, 3))
  testthat::expect_equal(sum(estimated$estimated_services), 20 + 30 + 4 + 20 + 3)
})

testthat::test_that("an estimate stays between 1 and 10", {
  estimated <- estimate_hidden_counts(dplyr::bind_rows(
    cell("34", 20, 10000), cell("34", NA, 0), cell("34", NA, 90000)
  ), verbose = FALSE)
  testthat::expect_equal(estimated$estimated_services, c(20, 1, 10))
})

testthat::test_that("a hidden row without a payment gets its group's average", {
  estimated <- estimate_hidden_counts(dplyr::bind_rows(
    cell("34", 20, 10000), cell("34", NA, 1000), cell("34", NA, 2000),
    cell("34", NA, "*")
  ), verbose = FALSE)
  testthat::expect_equal(estimated$estimated_services, c(20, 2, 4, 3))
  testthat::expect_equal(sum(estimated$has_payment), 3)
})

testthat::test_that("Hall of Shame: assistants and facilities aren't slings", {
  # an assistant is paid 16%, which would spoil the average
  estimated <- estimate_hidden_counts(dplyr::bind_rows(
    cell("34", 20, 10000), cell("34", 20, 1600, modifier = "80"),
    cell("34", 20, 40000, service_type = "F"), cell("34", NA, 1000)
  ), verbose = FALSE)
  surgeon_rows <- estimated[estimated$row_kind == "Surgeon", ]
  testthat::expect_equal(sum(surgeon_rows$estimated_services), 22)
})

testthat::test_that("a group without any shown count stops", {
  testthat::expect_error(
    estimate_hidden_counts(cell("34", NA, 1000), verbose = FALSE),
    "no shown count"
  )
})

testthat::test_that("shown rows of 11 to 20 test the estimate", {
  exact <- dplyr::bind_rows(cell("34", 12, 6000), cell("34", 18, 9000),
                            cell("34", 100, 50000), cell("16", 15, 9000),
                            cell("16", 60, 36000))
  tested <- test_on_shown_rows(estimate_hidden_counts(exact, verbose = FALSE))
  testthat::expect_equal(tested$estimated_over_true, c(1, 1))
  testthat::expect_true(all(tested$is_close))
  # small rows that are paid half as much would be underestimated
  biased <- dplyr::bind_rows(cell("34", 12, 3000), cell("34", 100, 50000),
                             cell("16", 15, 9000), cell("16", 60, 36000))
  tested <- test_on_shown_rows(estimate_hidden_counts(biased, verbose = FALSE))
  testthat::expect_false(tested$is_close[tested$specialty == "Urology"])
  testthat::expect_true(tested$is_close[tested$specialty == "OB/GYN"])
})

testthat::test_that("a tested row does not help to estimate itself", {
  # with itself included the ratio would look better than it is
  tested <- test_on_shown_rows(estimate_hidden_counts(dplyr::bind_rows(
    cell("34", 20, 5000), cell("34", 20, 10000), cell("16", 15, 100),
    cell("16", 15, 100)
  ), verbose = FALSE))
  testthat::expect_equal(
    tested$estimated_over_true[tested$specialty == "Urology"],
    (5000 / 500 + 10000 / 250) / 40
  )
})

national <- function(years, services) {
  tibble::tibble(year = years, national_services = services)
}
testthat::test_that("the estimated total is held against Medicare's", {
  estimated <- estimate_hidden_counts(dplyr::bind_rows(
    cell("34", 100, 50000), cell("34", NA, 2500),
    cell("49", 45, 90000, service_type = "F")
  ), verbose = FALSE)
  testthat::expect_true(
    test_on_national_totals(estimated, national(2012, 147))$is_close
  )
  testthat::expect_false(
    test_on_national_totals(estimated, national(2012, 120))$is_close
  )
  # a year without a national total yet is listed as not testable
  later <- test_on_national_totals(estimated, national(2013, 120))
  testthat::expect_true(is.na(later$is_close))
})

# ---- From cells to tables ----
make_cells <- function(years, urology_small, obgyn_small = 3) {
  # urologists fall by 20 rows a year, and hidden rows hold a known number
  purrr::imap(years, function(data_year, position) {
    dplyr::bind_rows(
      purrr::map(seq_len(40 - 2 * position), \(row) {
        cell("34", 15, 7500, data_year)
      }),
      purrr::map(1:40, \(row) cell("16", 15, 9000, data_year)),
      purrr::map(1:50, \(row) cell("34", NA, 500 * urology_small, data_year)),
      purrr::map(1:50, \(row) cell("16", NA, 600 * obgyn_small, data_year))
    )
  }) |>
    dplyr::bind_rows()
}

testthat::test_that("the tables hold the true totals", {
  years <- 2010:2015
  cells <- make_cells(years, urology_small = 2)
  true_urology <- 15 * (40 - 2 * seq_along(years)) + 50 * 2
  true_obgyn <- 15 * 40 + 50 * 3
  tables <- build_payment_tables(
    cells, national(years, true_urology + true_obgyn), verbose = FALSE
  )
  yearly <- tables$hidden_counts_by_year
  testthat::expect_equal(yearly$urology_services, true_urology)
  testthat::expect_equal(yearly$obgyn_services, rep(true_obgyn, 6))
  testthat::expect_equal(yearly$urology_pct,
                         100 * true_urology / (true_urology + true_obgyn))
  testthat::expect_equal(yearly$urology_average_hidden, rep(2, 6))
  testthat::expect_equal(yearly$obgyn_average_hidden, rep(3, 6))
  testthat::expect_true(all(tables$hidden_counts_tests$passed))
  testthat::expect_match(tables$hidden_counts_reading$reading,
                         "already under way")
})

testthat::test_that("a failed test keeps the old way", {
  cells <- make_cells(2010:2015, urology_small = 2)
  tables <- build_payment_tables(cells, national(2010:2015, 100),
                                 verbose = FALSE)
  testthat::expect_false(all(tables$hidden_counts_tests$passed))
  testthat::expect_match(tables$hidden_counts_reading$reading,
                         "could not settle")
})

testthat::test_that("a year short of payments is left out", {
  cells <- make_cells(2010:2016, urology_small = 2)
  cells$NCH_PAYMENT_AMT[cells$year == 2016 & is.na(cells$n_services)] <- "*"
  tables <- build_payment_tables(cells, national(2010:2016, 1300),
                                 verbose = FALSE)
  testthat::expect_equal(tables$hidden_counts_by_year$year, 2010:2015)
  testthat::expect_equal(tables$old_way_by_year$year |> unique(), 2010:2016)
})

testthat::test_that("the real 2025 file's layout is read with its payments", {
  # column names as in the 2025 file; the counts are made up
  file_path <- tempfile(fileext = ".csv")
  readr::write_lines(c(
    paste0("HCPCS_CD,HCPCS_INITIAL_MODIFIER_CD,PROVIDER_SPEC_CD,CARRIER_NUM,",
           "PRICING_LOCALITY_CD,TYPE_OF_SERVICE_CD,PLACE_OF_SERVICE_CD,",
           "HCPCS_SECOND_MODIFIER_CD,PSPS_SUBMITTED_SERVICE_CNT,",
           "PSPS_SUBMITTED_CHARGE_AMT,PSPS_ALLOWED_CHARGE_AMT,",
           "PSPS_DENIED_SERVICES_CNT,PSPS_DENIED_CHARGE_AMT,",
           "PSPS_ASSIGNED_SERVICES_CNT,PSPS_NCH_PAYMENT_AMT,",
           "PSPS_HCPCS_ASC_IND_CD,PSPS_ERROR_IND_CD,HCPCS_BETOS_CD"),
    "57288,,34,07302,00,2,22,,20,40000,12000,*,*,20,10000,N,0,P5A",
    "57288,,34,07302,00,2,22,51,*,*,*,*,*,*,1500.5,N,0,P5A"
  ), file_path)
  cells <- read_specialty_file(file_path, 2025, verbose = FALSE,
                               extra_columns = payment_column)
  estimated <- estimate_hidden_counts(cells, verbose = FALSE)
  testthat::expect_equal(estimated$estimated_services, c(20, 3.001))
})

testthat::test_that("a file without payments stops, and names the column", {
  file_path <- tempfile(fileext = ".csv")
  readr::write_csv(dplyr::select(cell("34", 20, 100), -"NCH_PAYMENT_AMT"),
                   file_path)
  testthat::expect_error(
    read_specialty_file(file_path, 2010, verbose = FALSE,
                        extra_columns = payment_column), "lacks: NCH_PAYMENT"
  )
})

testthat::test_that("payments are downloaded apart from the earlier extracts", {
  # the earlier extract has no payments, so it must not stand in for this one
  work_folder <- tempfile("extracts")
  source_path <- tempfile(fileext = ".csv")
  readr::write_csv(dplyr::select(cell("34", 20, 100), -"year", -"n_services"),
                   source_path)
  paths <- list(work_folder = work_folder, raw_folder = file.path(work_folder,
                                                                  "raw"))
  dir.create(file.path(work_folder, "specialty_slings"), recursive = TRUE)
  saveRDS("earlier", file.path(work_folder, "specialty_slings", "2012.rds"))
  download_specialty_slings(
    tibble::tibble(year = 2012, url = paste0("file://", source_path)), paths,
    size_reader = \(url) file.size(source_path), space_reader = \(x) 1e12,
    verbose = FALSE, extract_folder = payment_folder,
    extra_columns = payment_column
  )
  kept <- gather_specialty_cells(paths, 2012, FALSE, payment_folder,
                                 payment_column)
  testthat::expect_equal(kept$NCH_PAYMENT_AMT, "100")
  testthat::expect_equal(length(list.files(paths$raw_folder)), 0)
  testthat::expect_equal(
    readRDS(file.path(work_folder, "specialty_slings", "2012.rds")), "earlier"
  )
})

# ---- Check 3: room for a hidden sling ----
testthat::test_that("the limit is the smaller of services and money", {
  room <- limit_hidden_slings(tibble::tibble(
    hidden_services = c(0, 5, 500, 500, 2),
    hidden_allowed = c(0, 100, 900, 100000, 100000),
    low_price = 300
  ))
  testthat::expect_equal(room, c(0, 0, 3, 333, 2))
  # rounding can leave a hair under zero
  testthat::expect_equal(limit_hidden_slings(tibble::tibble(
    hidden_services = -1e-9, hidden_allowed = -0.004, low_price = 300
  )), 0)
})

testthat::test_that("a total well under the visible services stops", {
  testthat::expect_error(limit_hidden_slings(tibble::tibble(
    hidden_services = -50, hidden_allowed = 0, low_price = 300
  )), "less than")
})

testthat::test_that("room in one year is enough", {
  limits <- find_highest_limits(tibble::tibble(
    Rndrng_NPI = c("1", "1", "2", "2"), hidden_services = c(0, 9, 0, 0),
    hidden_allowed = c(0, 9000, 0, 0), low_price = 300
  ))
  testthat::expect_equal(limits$highest_limit, c(9, 0))
})

testthat::test_that("room is summed up without small groups", {
  room_rows <- function(n_none, n_little, n_more) {
    tibble::tibble(
      Rndrng_NPI = as.character(seq_len(n_none + n_little + n_more)),
      highest_limit = rep(c(0, 4, 60), c(n_none, n_little, n_more))
    )
  }
  shown <- summarise_room(room_rows(40, 30, 162))
  testthat::expect_equal(shown$n, c("40", "30", "162", "232"))
  testthat::expect_equal(shown$shown[4], "60 (4 to 60)")
  hidden <- summarise_room(room_rows(3, 30, 199))
  testthat::expect_equal(hidden$n, c("<11", "hidden", "199", "232"))
  testthat::expect_equal(hidden$shown[1:2], c("hidden", "hidden"))
})

# 300 made-up generalists: 1 to 100 still do slings, 101 to 200 bill without
# them, 201 to 300 stopped
write_room_inputs <- function(sling_allowed = 640) {
  input_folder <- tempfile("room_run")
  dir.create(input_folder)
  path_in <- function(...) file.path(input_folder, ...)
  physicians <- tibble::tibble(position = 1:300,
                               npi = as.character(1000000000 + position))
  sling_rows <- dplyr::bind_rows(
    tidyr::expand_grid(physicians, year = 2013:2014),
    tidyr::expand_grid(physicians[1:100, ], year = 2015:2023)
  )
  saveRDS(dplyr::transmute(
    sling_rows, Rndrng_NPI = .data$npi, puf_year = .data$year,
    Rndrng_Prvdr_Ent_Cd = "I",
    Rndrng_Prvdr_Type = ifelse(.data$position %% 2 == 0, "Urology",
                               "Obstetrics & Gynecology"),
    Rndrng_Prvdr_RUCA = 1, Rndrng_Prvdr_State_Abrvtn = "CO",
    HCPCS_Cd = "57288", Place_Of_Srvc = "F", Tot_Srvcs = 15, Tot_Benes = 15,
    Avg_Mdcr_Alowd_Amt = 640
  ), path_in("cache.rds"))
  readr::write_csv(tibble::tibble(npi = "1999999999", subspecialty = "x"),
                   path_in("abog.csv"))
  readr::write_csv(tibble::tibble(npi = "1999999998"), path_in("abu.csv"))
  connection <- DBI::dbConnect(RSQLite::SQLite(), path_in("medicare.sqlite"))
  on.exit(DBI::dbDisconnect(connection))
  purrr::walk(2013:2023, function(year) {
    active <- dplyr::filter(physicians, .data$position <= 200 | year < 2016)
    # everyone: 100 visible office visits at $100, and 30 visible drug units.
    # 101 to 140 hide nothing, 141 to 170 hide 5 cheap services, and 171 to 200
    # hide enough for slings
    has_sling <- year <= 2014 | active$position <= 100
    hidden_services <- dplyr::case_when(
      active$position <= 140 ~ 0, active$position <= 170 ~ 5, TRUE ~ 40)
    hidden_allowed <- dplyr::case_when(
      active$position <= 140 ~ 0, active$position <= 170 ~ 250, TRUE ~ 6400)
    medical_services <- 100 + 15 * has_sling + hidden_services
    medical_allowed <- 10000 + 15 * sling_allowed * has_sling + hidden_allowed
    is_masked <- active$position %in% c(150, 180)
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_", year), tibble::tibble(
        Rndrng_NPI = active$npi, Tot_Benes = 90,
        Tot_Srvcs = medical_services + 30,
        Tot_Mdcr_Alowd_Amt = medical_allowed + 60,
        # Medicare sometimes hides the split into medical and drug
        Med_Tot_Srvcs = ifelse(is_masked, NA, medical_services),
        Med_Tot_Mdcr_Alowd_Amt = ifelse(is_masked, NA, medical_allowed)
      )
    )
    visible_row <- function(rows, code, services, price, drug) {
      tibble::tibble(Rndrng_NPI = rows$npi, HCPCS_Cd = code,
                     HCPCS_Drug_Ind = drug, Place_Of_Srvc = "F",
                     Tot_Srvcs = services, Avg_Mdcr_Alowd_Amt = price)
    }
    DBI::dbWriteTable(
      connection, paste0("medicare_part_b_by_service_", year),
      dplyr::bind_rows(
        visible_row(active, "99213", 100, 100, "N"),
        visible_row(active, "J1234", 30, 2, "Y"),
        visible_row(active[has_sling, ], "57288", 15, sling_allowed, "N")
      ))
    DBI::dbWriteTable(connection, sprintf("MUP_DPR_RY25_P04_V10_DY%d_NPI",
                                          year - 2000),
                      tibble::tibble(PRSCRBR_NPI = as.numeric(active$npi),
                                     Tot_Clms = 30))
  })
  list(
    repo = study_repo, cache = path_in("cache.rds"), abog = path_in("abog.csv"),
    abu = path_in("abu.csv"), work_folder = path_in("work"),
    raw_folder = path_in("raw"), tables_folder = path_in("tables"),
    medicare_database = path_in("medicare.sqlite")
  )
}

testthat::test_that("the room for hidden slings runs from files to a table", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  inputs <- write_room_inputs()
  run_step <- function(step, counts = c(300, 100)) {
    run_hidden_room(inputs, step, counts, verbose = FALSE)
  }
  testthat::expect_error(run_step("full", c(398, 57)), "Found 300 generalists")
  room_table <- run_step("full")
  testthat::expect_equal(room_table$n, c("70", "0", "30", "100"))
  testthat::expect_equal(room_table$shown[1], "70 (70.0)")
  saved_table <- readr::read_file(file.path(
    inputs$tables_folder, "hidden_counts", "room_for_hidden_slings.csv"
  ))
  testthat::expect_no_match(saved_table, "1[05]0{3}")
})

testthat::test_that("Hall of Shame: a limit below the true slings is refused", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  # the totals leave the slings out, so the limit would be too low
  inputs <- write_room_inputs()
  connection <- DBI::dbConnect(RSQLite::SQLite(), inputs$medicare_database)
  purrr::walk(2022:2023, function(year) {
    DBI::dbExecute(connection, sprintf(paste(
      "UPDATE medicare_part_b_%d SET Med_Tot_Mdcr_Alowd_Amt = 10000",
      "WHERE Med_Tot_Mdcr_Alowd_Amt > 15000"), year))
  })
  DBI::dbDisconnect(connection)
  testthat::expect_error(
    run_hidden_room(inputs, "full", c(300, 100), verbose = FALSE),
    "less than|too low"
  )
})

# ---- The last-year rule on documented retirements ----
write_retirements <- function() {
  file_path <- tempfile(fileext = ".csv")
  readr::write_csv(tibble::tribble(
    ~npi, ~gold_label, ~subspecialty, ~retirement_year, ~confidence,
    ~medicare_billing_observed,
    "1000000201", "retired_clinical", "GO", 2016, "high", TRUE,
    "1000000202", "retired_clinical", "MIGS", 2017, "high", TRUE,
    "1000000203", "retired_clinical", "GO", 2015, "high", TRUE,
    # not confirmed, outside the files, never billing, or not retired
    "1000000204", "retired_clinical", "REI", 2018, "high", TRUE,
    "1000000205", "retired_clinical", "GO", 2024, "low", TRUE,
    "1000000206", "retired_clinical", "MFM", 2015, "medium", FALSE,
    "1000000001", "active", "GO", 2016, "high", TRUE
  ), file_path)
  file_path
}

testthat::test_that("the last-year rule is tried on confirmed retirements", {
  testthat::skip_if(study_repo == "", "SLING_REPO is not set")
  inputs <- write_room_inputs()
  gap_table <- run_retirement_test(inputs, write_retirements(),
                                   expected_doctors = 3, verbose = FALSE)
  # all three bill until 2015
  testthat::expect_equal(gap_table$median_gap, 1)
  testthat::expect_equal(gap_table$shortest_gap, 0)
  testthat::expect_equal(gap_table$longest_gap, 2)
  testthat::expect_error(
    run_retirement_test(inputs, write_retirements(), expected_doctors = 7,
                        verbose = FALSE), "Found 3"
  )
})
