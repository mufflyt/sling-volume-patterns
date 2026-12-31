# Written before R/22c_county_plans.R. All physicians and counties are made up.
purrr::walk(list.files(testthat::test_path("..", "..", "R"),
                       pattern = "^[0-2].*\\.R$", full.names = TRUE), source)

write_county_zip <- function(county_lines, header = paste0(
  "State Name,County Name,FIPSST,FIPSCNTY,FIPS,SSAST,SSACNTY,SSA,Eligibles,",
  "Enrolled,Penetration"
)) {
  folder <- tempfile("county_zip")
  dir.create(folder)
  csv_path <- file.path(folder, "State_County_Penetration_MA.csv")
  writeLines(c(header, county_lines), csv_path)
  zip_path <- file.path(folder, "counties.zip")
  utils::zip(zip_path, csv_path, flags = "-jq")
  zip_path
}

testthat::test_that("Hall of Shame: county codes that lose zeros or repeat", {
  # Alabama's 01001 is stored as 1001, and Los Angeles has several SSA codes
  zip_path <- write_county_zip(c(
    'Alabama,Autauga,1,1,1001,01,000,01000,"10,000","2,500",25.00%',
    'California,Los Angeles,6,37,6037,05,200,05200,"1,000,000","400,000",40%',
    "California,Los Angeles,6,37,6037,05,210,05210,100,20,20%",
    "Texas,Tiny,48,301,48301,45,999,45999,50,*,",
    "Alaska,Dotted,02,016,02016,02,016,02016,40,.,.",
    "Pending,Unknown,,,,,,,30,10,"
  ))
  counties <- read_county_plans(zip_path, 2013, FALSE)
  testthat::expect_equal(counties$county, c("01001", "06037"))
  testthat::expect_equal(counties$plan_pct[1], 25)
  testthat::expect_equal(counties$plan_pct[2], 100 * 400020 / 1000100)
})

testthat::test_that("Hall of Shame: more people enrolled than eligible", {
  # Medicare's July 2013 file has one such county and July 2023 has three
  zip_path <- write_county_zip(c(
    'Puerto Rico,Rio Grande,72,119,72119,40,590,40590,"4,035","4,683",116.06%',
    'Puerto Rico,San Juan,72,127,72127,40,630,40630,"1,000","700",70.00%',
    "Virgin Islands,All enrolled,78,020,78020,48,020,48020,900,900,100.0%",
    "Alabama,Autauga,1,1,1001,01,000,01000,1000,250,25.00%"
  ))
  counties <- read_county_plans(zip_path, 2013, FALSE)
  testthat::expect_equal(counties$county, c("01001", "72127"))
  # a surgeon there gets the state's figure from the counties that are left
  placed <- place_zips("00745", tibble::tibble(zip = "00745", county = "72119"),
                       counties, counties, FALSE)
  testthat::expect_equal(placed$placed_by, "State")
  testthat::expect_equal(placed$plan_first, 70)
})

testthat::test_that("a file with many impossible counties still stops", {
  zip_path <- write_county_zip(paste0(
    "Alabama,Bad,1,", 1:30, ",", 1000 + 1:30, ",01,000,01000,100,",
    rep(c(150, 30), each = 15), ","
  ))
  testthat::expect_error(read_county_plans(zip_path, 2013, FALSE), "Unusable")
})

testthat::test_that("a file without the expected columns stops", {
  zip_path <- write_county_zip("Alabama,1001,5", "State Name,FIPS,Total")
  testthat::expect_error(read_county_plans(zip_path, 2013, FALSE), "lacks")
})

testthat::test_that("a ZIP area goes to the county with most of its land", {
  area_path <- tempfile(fileext = ".txt")
  writeLines(c(
    paste0("\ufeff", "OID_ZCTA5_20|GEOID_ZCTA5_20|GEOID_COUNTY_20|AREALAND_PART"),
    "1|02139|25017|900", "1|02139|25025|100", "||01001|5000",
    "2|80204|08031|700"
  ), area_path)
  areas <- read_zip_areas(area_path, FALSE)
  testthat::expect_equal(areas$zip, c("02139", "80204"))
  testthat::expect_equal(areas$county, c("25017", "08031"))
})

testthat::test_that("Hall of Shame: ZIP codes stored as numbers", {
  testthat::expect_equal(
    clean_zip(c("2139", "2139.0", "02139", "021394307", "21394307", "80204",
                "", NA, "ABC")),
    c("02139", "02139", "02139", "02139", "02139", "80204", NA, NA, NA)
  )
})

toy_areas <- tibble::tibble(
  zip = c("44101", "44102", "44103", "06101", "80204"),
  county = c("39035", "39035", "39093", "09003", "08031")
)
toy_first <- tibble::tibble(
  county = c("39035", "39093", "09003", "09001", "08031"),
  eligible = 100, enrolled = c(20, 40, 10, 30, 30),
  plan_pct = c(20, 40, 10, 30, 30)
)
toy_last <- tibble::tibble(
  # Connecticut's counties became planning regions with new codes
  county = c("39035", "39093", "09110", "08031"),
  eligible = 100, enrolled = c(50, 70, 60, 40), plan_pct = c(50, 70, 60, 40)
)

testthat::test_that("Hall of Shame: hospital ZIPs and Connecticut's new codes", {
  placed <- place_zips(c("44101", "44195", "06101", "80204", "99999", NA),
                       toy_areas, toy_first, toy_last, FALSE)
  testthat::expect_equal(placed$placed_by, c(
    "ZIP code area", "First three digits", "State", "ZIP code area",
    "Not placed", "Not placed"
  ))
  # 44195 is a hospital: two areas in one county and one in the next
  testthat::expect_equal(placed$plan_first[2], (20 + 20 + 40) / 3)
  testthat::expect_equal(placed$plan_last[2], (50 + 50 + 70) / 3)
  # Connecticut: all of its rows in each year
  testthat::expect_equal(placed$plan_first[3], 20)
  testthat::expect_equal(placed$plan_last[3], 60)
  testthat::expect_true(all(is.na(placed$plan_first[5:6])))
})

expect_right_zips <- function(driver, database_path) {
  writer <- DBI::dbConnect(driver, database_path)
  DBI::dbWriteTable(writer, "medicare_part_b_by_service_2013", data.frame(
    Rndrng_NPI = c("1000000001.0", "1000000001.0", "1000000002", "1000000003",
                   "1000000004", "1000000005", "1000000005"),
    HCPCS_Cd = c("57288", "57288", "57288", "99213", "57288", "57288", "57288"),
    Place_Of_Srvc = c("F", "F", "F", "O", "F", "F", "O"),
    Rndrng_Prvdr_Zip5 = c("2139", "2139", "80204", "80204", NA, "80204", "")
  ))
  DBI::dbDisconnect(writer)
  zips <- read_surgeon_zips(database_path, 2013, "57288", FALSE)
  testthat::expect_equal(zips$Rndrng_NPI, paste0("100000000", c(1, 2, 5)))
  testthat::expect_equal(zips$zip, c("02139", "80204", "80204"))
}

testthat::test_that("the ZIP query reads one ZIP code a surgeon from DuckDB", {
  testthat::skip_if_not_installed("duckdb")
  expect_right_zips(duckdb::duckdb(), tempfile(fileext = ".duckdb"))
})

testthat::test_that("the same query works in SQLite", {
  testthat::skip_if_not_installed("RSQLite")
  expect_right_zips(RSQLite::SQLite(), tempfile(fileext = ".sqlite"))
})

make_toy_rows <- function(general_after = 60) {
  # each group has its own county; only generalists' county grows more
  set.seed(57288)
  groups <- rep(c("URPS (OB/GYN)", "URPS (urology)", "Urology",
                  "General OB/GYN"), each = 100)
  first_rows <- tibble::tibble(
    Rndrng_NPI = as.character(1:400), puf_year = 2013L, Place_Of_Srvc = "F",
    specialty_group = groups, n_patients = 11 + stats::rpois(400, 9),
    n_services = n_patients,
    plan_first = 30, plan_last = ifelse(groups %in% groups[c(1, 101)], 52,
                                        general_after),
    placed_by = "ZIP code area"
  )
  last_rows <- first_rows |>
    dplyr::filter(as.integer(Rndrng_NPI) %% 4 != 0 |
                    specialty_group == "URPS (OB/GYN)",
                  !(specialty_group == "Urology" &
                      as.integer(Rndrng_NPI) %% 2 == 1)) |>
    dplyr::mutate(puf_year = 2023L, plan_first = NA, plan_last = NA,
                  placed_by = NA)
  dplyr::bind_rows(first_rows, last_rows)
}
toy_losses <- tibble::tibble(loss = c("Large", "Small"), kept = c(.7, .85))
run_toy <- function(rows = make_toy_rows()) {
  check_county_plans(rows, toy_losses, 52, c(4.6, 8.8), 2013, 2023, 20, 1,
                     FALSE)
}

testthat::test_that("a county difference comes back as the same gap", {
  # 70 of 100 outside plans, then 48 or 40: the gap at 52% must be 8 points
  county_check <- run_toy()
  testthat::expect_equal(county_check$county_gap$gap_points, 8)
  testthat::expect_equal(county_check$county_gap$gap_low, 8)
  testthat::expect_equal(county_check$county_gap$gap_high, 8)
  testthat::expect_equal(county_check$county_gap$change_difference, 8)
})

testthat::test_that("same counties mean no gap and the equal-loss answer", {
  same <- run_toy(make_toy_rows(52))
  testthat::expect_equal(same$county_gap$gap_points, 0)
  testthat::expect_equal(same$county_rise$pct_county_loss,
                         same$county_rise$pct_equal_loss)
  earlier <- check_cut_off(make_toy_rows(52), toy_losses, 2013, 2023, 5, 1,
                           FALSE)$rise |>
    dplyr::filter(approach == cut_off_approaches[1])
  testthat::expect_equal(same$county_rise$pct_equal_loss, earlier$pct_of_rise)
})

testthat::test_that("more growth for generalists explains more of the rise", {
  county_check <- run_toy()
  testthat::expect_true(all(county_check$county_rise$added_pct > 0))
})

testthat::test_that("the three readings follow the plan", {
  testthat::expect_match(read_county_gap(-1, 4.5, c(4.6, 8.8)), "less than")
  testthat::expect_match(read_county_gap(8.9, 12, c(4.6, 8.8)), "enough")
  testthat::expect_match(read_county_gap(1, 4.7, c(4.6, 8.8)), "can't settle")
  testthat::expect_match(read_county_gap(4, 12, c(4.6, 8.8)), "can't settle")
})

testthat::test_that("growth that removes surgeons shows in the listed table", {
  rows <- make_toy_rows()
  still_there <- rows$Rndrng_NPI[rows$puf_year == 2023]
  rows <- dplyr::mutate(rows, plan_last = ifelse(
    puf_year == 2013, ifelse(Rndrng_NPI %in% still_there, 50, 57), NA
  ))
  listed <- run_toy(rows)$still_listed
  testthat::expect_equal(listed$difference, c(7, 7))
})

testthat::test_that("a surgeon in two places of service counts once there", {
  rows <- make_toy_rows()
  office <- dplyr::filter(rows, puf_year == 2013, Rndrng_NPI == "4") |>
    dplyr::mutate(Place_Of_Srvc = "O")
  testthat::expect_no_error(run_toy(dplyr::bind_rows(rows, office)))
})

testthat::test_that("too many surgeons without a county stops the check", {
  rows <- make_toy_rows() |>
    dplyr::mutate(lost = puf_year == 2013 & Rndrng_NPI %in% 201:240,
                  plan_first = ifelse(lost, NA, plan_first),
                  plan_last = ifelse(lost, NA, plan_last),
                  placed_by = ifelse(lost, "Not placed", placed_by))
  testthat::expect_error(run_toy(rows), "without a county")
})

testthat::test_that("the tables hold no counts, places or provider numbers", {
  purrr::iwalk(run_toy(), function(one_table, table_name) {
    testthat::expect_false(any(stringr::str_detect(
      names(one_table), "^n_|npi|zip|fips|state$"
    )), info = table_name)
  })
})

testthat::test_that("the grid of losses agrees with the earlier checks", {
  rows <- make_toy_rows()
  grid <- calculate_loss_grid(rows, 2013, 2023, seq(0, 70, 5), FALSE)
  testthat::expect_equal(nrow(grid), 15^2)
  pick <- function(uro, general) {
    grid$pct_of_rise[grid$urogynecologist_loss_pct == uro &
                       grid$generalist_loss_pct == general]
  }
  testthat::expect_equal(pick(0, 0), 0)
  earlier <- check_cut_off(rows, toy_losses, 2013, 2023, 5, 1, FALSE)$rise |>
    dplyr::filter(approach == cut_off_approaches[1])
  testthat::expect_equal(pick(30, 30), earlier$pct_of_rise[1])
  testthat::expect_equal(pick(15, 15), earlier$pct_of_rise[2])
  # more loss among generalists raises the share, among urogynecologists not
  testthat::expect_gt(pick(15, 30), pick(15, 15))
  testthat::expect_lt(pick(30, 15), pick(15, 15))
  testthat::expect_setequal(names(grid), c("urogynecologist_loss_pct",
                                           "generalist_loss_pct",
                                           "predicted_rise", "pct_of_rise"))
})
