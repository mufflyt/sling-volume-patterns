# Sling manuscript revision analysis

Run `Rscript run_revision_analysis.R` from this folder. The tests run first, then every table and figure is rebuilt.

Since December 27, 2026 it reads the `_dec27` inputs, which come from the complete Medicare files, plus the 2024 totals. The `_aug18` inputs are the published counts, which were cut off for 2018 to 2023. They stay as a regression fixture and are not used for any table or figure.

- `inputs/`: yearly tables of August 18, the enrollment file from the study repository, and CMS national totals for code 57288 copied by hand from the public Geography and Service data (2013 to 2024).
- `R/`: functions. `05_full_rerun_helpers.R` is for the provider-level rerun and is tested only on made-up rows.
- `tables/`, `figures/`: built by the script. Tables S1 to S3 and Table 2 use them.
- `manuscript/`: tracked-changes draft, supplement and review check.

No physician-level data are stored here.

**Left out of this repository:** result folders (`tables_2024/`, `work_private/`, `figures/`, `manuscript/`), earlier versions of the plans (`plans_kept/`), and the script that lists surgeons by name.

**Tests:** from this folder, `SLING_REPO=.. Rscript -e 'testthat::test_dir("tests/testthat")'`.

## Adding 2024

`run_2024_update.R` uses the study repository's own classification code. Run it in this order and stop at the first failure:

1. `SLING_REPO=/path/to/sling-volume-patterns Rscript -e 'testthat::test_dir("tests/testthat")'`
2. `Rscript run_2024_update.R check` before downloading anything. It stops if the ABOG roster, the ABU roster or the provider-year cache is missing.
3. Download the 2024 file (`PHY_R26_P05_V10_D24_Prov_Svc.csv`, about 3 GB) into the raw folder.
4. `Rscript run_2024_update.R trial`, then `Rscript run_2024_update.R full`.

Set paths with SLING_REPO, SLING_CACHE, SLING_RAW_FOLDER, SLING_ABOG, SLING_ABU, SLING_CERTYEAR, SLING_WORK_FOLDER and SLING_TABLES_FOLDER. The cache may be puf_merged.rds or puf_classified.rds.

The full step stops if a year has fewer or more sling rows than Medicare publishes, or if a 2013 to 2017 yearly total differs from the published one by more than 2%. Only the CSV files in `tables_2024/` leave the computer. They hold yearly totals, and the code refuses to write an NPI. `work_private/` holds provider rows and stays local.

## Generalists who keep doing slings

`run_generalists.R` follows `GENERALIST_PLAN.md`. It uses 2013 to 2023 and does not wait for the 2024 file. The paths are the same as above, plus SLING_DOCTOR_FILES, a folder with Medicare's archived doctor files unzipped (each archive in its own subfolder). December 2014 and November 2015 matter most, because later files drop surgeons who left. The code finds the CSV files that have NPI, sex and graduation year, and stops if none does.

1. `Rscript run_generalists.R check` shows how often each characteristic is known, without comparing groups.
2. `Rscript run_generalists.R trial`, then `Rscript run_generalists.R full`.

Only the CSV files in `tables_2024/generalists/` leave the computer. Counts under 11 are hidden.

### Did the others leave practice?

Part 2 of the plan. Set SLING_MEDICARE_DB if the database is not at `/Volumes/MufflySamsung/DuckDB/nber_my_duckdb.duckdb`; it is opened read-only.

1. `Rscript run_generalists.R activity-check` looks for one table a year and confirms that sling surgeons appear in the billing files.
2. `Rscript run_generalists.R activity-trial`, then `Rscript run_generalists.R activity-full`.

Results go to `tables_2024/generalists/activity/`.

## When the study's local files are missing

`run_prepare_inputs.R` rebuilds the yearly sling file and both rosters in `work_private/`, from the Medicare database and rosters already on the computer:

`Rscript run_prepare_inputs.R <abu_all_urps_2026-07-22.csv> <canonical_abog_npi_LATEST.csv> [more ABOG rosters]`

- The urology roster must give the 355 physicians the manuscript reports.
- Each ABOG roster is tried, and the one closest to the published surgeon counts is kept.
- Every year must have exactly as many sling rows as Medicare publishes (`inputs/cms_sling_row_counts.csv`, copied from data.cms.gov on December 26 and 27, 2026).
- Yearly services must agree within 2% and each specialty's surgeon counts within 3% of the published table, in all 11 years. The files behind the published 2018 to 2023 counts were cut off partway, so for those years the rebuilt rows are cut at the same place before they are compared. Only the total picks the place, so the split by specialty is a real test.
- The complete rows, not the cut ones, are saved for the later steps. The check tables go to `tables_2024/checks/`.

The other scripts then find the rebuilt files by themselves. Point SLING_REPO at a current copy of the study code (commit f62613c or later). If the database has a 2024 service table, no download is needed.

## Certification dates

`Rscript run_certification_years.R <ABOG roster> [more ABOG rosters]`, after `run_prepare_inputs.R` and before `run_whole_study.R`. The roster that matches the paper may have no `sub1startdate` column, so the dates may come from another roster. They are used only if they give the paper's certification-gated share (46.3% in 2013, 74.2% in 2023) within one point, on rows cut where the paper's files stopped. If none does, the whole study still runs and writes "not rerun" for the values that need the dates.

## The whole study on complete files

`run_whole_study.R trial`, then `full`, after `run_prepare_inputs.R` and `run_certification_years.R`. It reruns the study repository's own code (cohort, yearly tables, models, every value and table in the manuscript) on the complete 2013 to 2023 rows and writes them to `tables_2024/whole_study/`. The study's folder is read, never changed. It does not need the 2024 file.

## Is the loss of generalists particular to slings?
`run_comparison.R check`, then `trial`, then `full`. Needs the rebuilt inputs from `run_prepare_inputs.R`. Writes `comparison/` inside the tables folder: coverage, participation, yearly_change, sling_contrasts and urogynecology_share. See Part 3 of `GENERALIST_PLAN.md`.

## Are there enough slings in the Medicaid file?

A first count only, defined in `MEDICAID_COUNT_PLAN.md`. Set MEDICAID_NPPES to the unzipped `npidata_pfile_*.csv` (not the fileheader), then run `run_medicaid_count.R check`, `trial` (2018 only) and `full`, after `run_prepare_inputs.R`. The Medicaid file (`medicaid_provider_spending_verified.duckdb`, table `spending`) is found on the external drive and opened read-only; MEDICAID_DB and MEDICAID_TABLE name another copy. It stops if the file doesn't have 238,015,729 rows. Reading NPPES takes several minutes. Only group totals are written, to `tables_2024/medicaid/` (the trial goes to `medicaid_trial/`).

## Is the loss of generalists unusual?

`run_tracing.R check <ABOG rosters with dates>`, then `trial` and `full` with the same rosters, after `run_prepare_inputs.R`. It traces urogynecologists the way the generalists were traced and compares the two, before and after adjustment for starting volume (Part 4 of `GENERALIST_PLAN.md`). The rosters supply certification dates only. The full step stops if the generalists differ from the ones already reported (78, 232, 31 and 57 by status). Uses SLING_DOCTOR_FILES and SLING_MEDICARE_DB, both read-only. Group totals go to `tables_2024/tracing/`.

Result, December 27: 253 of 444 urogynecologists and 78 of 398 generalists had visible slings again (ratio 2.38 after adjustment for starting volume, 95% confidence interval 1.92 to 2.96). It is in both drafts as an exploratory analysis, with the tables in parts D to F of Supplementary Table S7 (full draft) and S8 (clinical version). `inputs/tracing_status_dec27.csv` holds the group totals.

### Does being seen in one or both starting years explain it?

`run_starting_years.R check <the same rosters>`, then `trial` and `full` (Part 5 of `GENERALIST_PLAN.md`). It repeats the tracing, stops unless the 398 generalists and the main ratio (2.38, 1.92 to 2.96) come out as reported, and adds three tables: `starting_years_counts`, `starting_years_ratios` and `starting_years_reading`. Everything goes to `tables_2024/starting_years/`. Physician numbers are hidden in its log, also inside warnings.

## 2024 rate and the possible URPS share

Added December 27. The female Part B count for 2024 comes from CMS table MDCR ENROLL AB 11, the same table as 2013 to 2023, also in person-years. From 2024 CMS leaves out people whose only Part B cover is the immunosuppressive drug benefit, a small group. The 2024 rate is shown but stays out of the main trends; `table_s8_rate_trends_with_2024.csv` includes it.

The lowest and highest possible URPS shares now divide services by national services. They were divided by national patients before, which mixed units and made the range too narrow (44% to 85% in 2023, now 35% to 88%).

Result of the starting-years check, December 27: the difference remains. Adjusted for one or both starting years the ratio is 2.37 (1.90 to 2.95); among the 470 physicians seen in both years it is 1.74 (1.39 to 2.19). It is in both drafts as exploratory, in part G of Supplementary Table S7 (full draft) and S8 (primary). `inputs/starting_years_dec27.csv` holds the group totals.

The primary manuscript is `manuscript/Sling manuscript, PRIMARY.docx`, version 10 of December 28, 2026, set up for the International Urogynecology Journal, with a separate title page and supplement. Its figures are the `paper_` files in `figures/four_groups/`; Appendix 7 is `appendix_7_concentration.png` there. Version 3 used the `clinical_figure_` files. Earlier and longer versions are in `manuscript/Reference versions/`.

## Extra figures

`run_showcase_figures.R` draws five extra figures with `make_showcase_figures()` in `R/18_showcase_figures.R`, for a talk, a poster or the paper. They read saved group totals only: `inputs/tracing_status_dec27.csv`, `inputs/annual_specialty_volume_with_2024.csv`, `inputs/risk_ratios_dec27.csv`, `inputs/urologist_procedures_dec27.csv` and `tables/table_s1_ascertainment_by_year.csv`. The code stops if a count is under 11. The figures in the paper are unchanged.

## Four types of surgeon

Added December 28. `run_four_group_figures.R` draws the paper's figures and the five extra ones for general urologists, general OB/GYNs, and urogynecologists trained in OB/GYN or in urology. It reads saved group totals only and writes to `figures/four_groups/`. The counts 213 and 40 are recovered from the saved unadjusted risk ratios, and the code stops unless they are whole numbers that add up to 253.

`run_four_groups.R check <the same rosters>`, then `trial` and `full` (Part 6 of `GENERALIST_PLAN.md`), splits what the saved totals can't. It needs the physician-level files, so it runs only where the Medicare database is. Group totals go to `tables_2024/four_groups/`. It ran in full on December 28, and the results are in version 8 (Results, Appendixes 1 and 10).

## The three free checks

`FREE_CHECKS_PLAN.md` was written on December 28, 2026, before any result. After `run_prepare_inputs.R`:

1. `Rscript run_free_checks.R trial <ABOG rosters with dates>`, then `full` with the same rosters. Check 1 asks whether the 11-patient cut-off could create the rise by itself. Check 2 splits the rise into surgeons no longer observed, newly observed, observed in both years, and changed group. Group totals go to `tables_2024/free_checks/`.
2. `Rscript run_free_checks.R sample`, with MEDICAID_NPPES set, writes two blank sheets of 100 physicians and an answer key to `work_private/hand_check/`. They have names or provider numbers and stay on the computer. Give each person only their own sheet, not the answer key.
3. When both sheets are filled in, put the settled answers for rows that differ or are unclear in `joint_answers.csv` (`record_id`, `ever_certified`) in the same folder, and run `Rscript run_free_checks.R score`.

The full step stops unless it finds 1,507 physicians, 139,296 services, and the rise of 16.4 points. Checks 1 and 2 ran on December 28; the group totals are in `tables/free_checks/` and in Appendix 15 of the supplement. Check 3 has not been done.

`R/21_trend_checks.R` holds the checks of whether the rise was steady, from yearly totals.

## Adding 2010 to 2012

`run_earlier_years.R` follows `EARLIER_YEARS_PLAN.md`. It is a supporting check, and the main analysis stays 2013 to 2023. It ran in full on December 28, 2026: part 1 is in version 9 (Appendix 16), and no 2012 surgeon file was found for part 2.

1. Set SLING_RAW_FOLDER, then `Rscript run_earlier_years.R download`. It fetches 14 public specialty files from data.cms.gov (`inputs/specialty_file_addresses.csv`, copied from Medicare's catalog; all 14 worked on December 28, 2026), one at a time. From each it keeps the sling rows in `work_private/specialty_slings/` and removes the file it fetched. It stops if a download is not whole or if under 20 GB would be left on the drive. Files that were already there are never removed.
2. Put `Medicare_Provider_Util_Payment_PUF_CY2012.txt` in the same folder if it can still be found. A `medicare_part_b_by_service_2012` table in the database also works. Without either, only part 1 runs.
3. `Rscript run_earlier_years.R check` reads the files and shows row counts, no results.
4. `Rscript run_earlier_years.R trial`, then `Rscript run_earlier_years.R full`.

Only the CSV files in `tables_2024/earlier_years/` leave the computer.

## Testing a better matching to the OB/GYN board's list

`run_npi_matching.R` follows version 2 of `NPI_MATCHING_PLAN.md` and its amendments. It is a read-only validation. `full` ran on real data on December 28, 2026, and a trial of 10 look-ups followed that evening. No match has been judged yet. `LOOKUP_PROTOCOL.md` says how the look-ups are done and how a match is judged. After the look-ups, `adjudicate` checks that every case is accounted for and makes the two reviewers' sheets. `account` writes the ledger, which stays on the computer, and the tables of coverage, precision, recall among confirmed matches and discrepancies. It changes no crosswalk, cohort or manuscript number. Version 1 of the plan is in `plans_kept/`.

Each step is `Rscript run_npi_matching.R <step> <board list>`. Run them in this order, and read each result before the next:

1. `check` looks for every file and column. Nothing is matched.
2. `trial`, then `full`. `full` first records a checksum of every input and stops at the end if one has changed.
3. `calibrate` sets 60 in 100 surgeons aside for the test and makes sheets for some of the others, in `work_private/npi_validation/calibration`. One reviewer collects sources in `evidence.csv`. Two others then fill in `reviewer_1.csv` and `reviewer_2.csv` apart from each other.
4. `learn` reads the sheets. The first time, it writes `person_answers.csv`, with every difference, every unclear case and 50 agreed cases for a person. Run it again once that is filled in.
5. `freeze` fixes the points and limits. To change them, edit `R/27_npi_matching.R` and run `full` again first.
6. `test` draws 360 accepted links among the surgeons set aside, with sheets in `work_private/npi_validation/test`. They are filled in the same way.
7. `judge` scores them. The rule passes only if at least 300 links are settled and none is wrong.

The matching is judged by `tables_2024/npi_validation/accuracy/standard.csv`, never by the rise. Set MEDICAID_NPPES to the unzipped `npidata_pfile` and SLING_DOCTOR_FILES to the folder with Medicare's doctor files. Names, provider numbers and the ledger stay in `work_private/npi_validation/`.

## Medicare Advantage by county

`COUNTY_PLAN.md` was written on December 30, 2026, before any result. `run_county_plans.R download` gets three public files (two from cms.gov, one from census.gov; `inputs/county_file_addresses.csv`) into SLING_COUNTY_FOLDER. `check` reads every file and shows no result, then `trial` and `full` write group tables to `tables_2024/county_plans/`. Surgeons' 2013 ZIP codes are read from the Medicare database, opened read-only, and are not saved. The same run writes `loss_grid.csv`, a grid of unequal losses for a heat map.

`R/18f_supplement_figures.R` draws two charts for Appendix 15: the waterfall of the sources of the increase (`figures/four_groups/appendix_15_waterfall.png`, in version 23) and the heat map of unequal losses, which needs `loss_grid.csv` from `run_county_plans.R full`.

## Does the result depend on when a surgeon counts as certified?

Plan: `CERTIFICATION_TIMING_PLAN.md`. Code: `R/34_certification_timing.R`. Tests: `test-certification-timing.R` and `test-certification-timing-run.R`.

```
Rscript run_certification_timing.R trial <ABOG rosters with dates>
Rscript run_certification_timing.R full  <the same rosters>
```

It compares the paper's rule (certified in any year) with counting from the year of certification and from the first full year after it. Set `SLING_UROLOGY_YEARS` to a file with `npi` and `cert_year` if the urology board gives the years.

## Did the generalists with no Medicare activity opt out?

Code: `R/35_medicare_optout.R`. Tests: `test-medicare-optout.R` and `test-medicare-optout-run.R`. Written December 30, 2026, before any result.

`find_medicare_optouts()` says which doctors opted out of Medicare and when. Medicare's opt-out list shows only who is opted out now, so the function reads the monthly lists together (April 2023 to March 2026). It then also finds doctors who opted out and came back. An opt-out that ended before April 2023 can't be seen. It works for any list of provider numbers.

The isochrones repository has an older check, `check_optout_status()` in `R/load_optout_to_duckdb.R`. It looks doctors up in one month's list inside the shared database, so it misses those who left the list. Nothing there was changed or copied.

```
Rscript run_optout_check.R download   # 36 free lists, from data.cms.gov
Rscript run_optout_check.R check      # every list complete?
Rscript run_optout_check.R trial      # 150 generalists
Rscript run_optout_check.R full       # all 398
```

It needs the same private files and Medicare database as `run_generalists.R activity-full`. `full` stops unless it first finds the paper's 398 generalists and 57 with no Medicare activity. It writes group counts only, to `generalists/activity/opted_out.csv`, with counts of 1 to 10 hidden. The lists hold doctors' names and stay on the computer. `download` takes the addresses in `inputs/optout_list_addresses.csv`, copied from data.gov's page of the lists on December 31, 2026. The first version looked the lists up in Medicare's own catalog and stopped on the first real run, because the catalog had no single entry with the expected name. Lists after March 2026 are left out: they add nothing about 2022 and 2023. Up to 3 lists may be missing, but not the first.

How the result will be read: a doctor who opted out on any day of 2022 or 2023 could not bill Medicare then, and may still have operated on other patients. So that doctor's silence does not show that they stopped. The number does not change the paper's counts.

## Do the generalists with no Medicare activity have a deactivated NPI?

Code: `R/36_npi_deactivation.R`. Tests: `test-npi-deactivation.R` and `test-npi-deactivation-run.R`. Written December 31, 2026, before any result.

The registry of provider numbers (NPPES) publishes a free monthly report of every number that is deactivated, with the date. `find_deactivated_npis()` looks doctors up in it. The isochrones repository has a script that downloads the same report, `R/NPPES_deactivated_download.R`; it is not used or changed.

```
Rscript run_npi_deactivation.R download   # one free report, the newest
Rscript run_npi_deactivation.R check      # complete?
Rscript run_npi_deactivation.R trial      # 150 generalists
Rscript run_npi_deactivation.R full       # all 398
```

It needs the same private files and Medicare database as the opt-out check, and `full` stops unless it first finds the paper's 398 and 57. It writes group counts only, to `generalists/activity/npi_deactivated.csv`, with counts of 1 to 10 hidden.

How the result will be read: a deactivated number means the doctor can no longer bill or prescribe under it, usually after retirement or death, but the report gives no reason. An active number shows nothing, because many retired doctors never close theirs. So the count is the smallest number who left, not the whole number. The number does not change the paper's counts.

## When were they last observed in Medicare?

Code: `R/38_last_medicare_year.R`. Tests: `test-last-medicare-year.R`. Written December 31, 2026, before any result.

For the 57 generalists with no Medicare activity in 2022 and 2023, `run_last_year_check()` takes the last year in Medicare's billing or prescribing files. It gives medians and interquartile ranges, three periods fixed in advance (2013 to 2015, 2016 to 2018, 2019 to 2021), the years since the last observed sling, and the years until the NPI was deactivated. Groups of 1 to 10 are hidden.

```
Rscript run_last_medicare_year.R trial   # 150 generalists
Rscript run_last_medicare_year.R full    # all 398, of whom 57 are described
```

It needs the report that `run_npi_deactivation.R download` gets, in `SLING_DEACTIVATED_FOLDER`.

How the result will be read: the year is the last one with more than 10 fee-for-service patients or more than 10 prescription claims. It is "last observed in Medicare", never a retirement year. The number does not change the paper's counts.

## Check any NPIs against both lists

Code: `R/37_check_npis.R`. Tests: `test-check-npis.R`. `check_npi_deactivated()` and `check_npi_opted_out()` take a CSV file or a series of NPIs and give back one row for each, in the same order. They get the free lists the first time and keep them in `npi_lists`. Both work outside this study too.

## Three added checks on hidden counts

Plan: `HIDDEN_COUNTS_PLAN.md`, dated December 31, 2026. Code: `R/39_hidden_counts.R`. Tests: `test-hidden-counts.R`.

```
Rscript run_hidden_counts.R download   # 16 national files, one at a time
Rscript run_hidden_counts.R national   # 2010 to 2025, hidden counts from payments
Rscript run_hidden_counts.R trial      # 150 generalists
Rscript run_hidden_counts.R full       # room for hidden slings, all 398
Rscript run_hidden_counts.R retired    # the last-year rule on 7 retirements
```

`national` estimates the counts that Medicare hides from the payments it still shows, adds 2024 and 2025, and says whether the estimate passes the two tests fixed in the plan. `full` gives the most slings that each generalist who still bills could have hidden. `retired` reads `retirement_gold_standard_v1.csv` of the isochrones repository, at the path in `SLING_RETIREMENTS`, and changes nothing in it. Group numbers go to `tables_2024/hidden_counts`. The paper's numbers don't change.

The idea for `national` comes from Kurland and others (MIT license, doi 10.5281/zenodo.23134875).

## Every physician type that did a sling

`run_all_physician_types.R` follows `ALL_PHYSICIAN_TYPES_PLAN.md`, written December 31, 2026 before any of its numbers. The paper left out sling rows that Medicare lists as "Undefined Physician type" or another specialty, some of them from surgeons already in the study. Run `count`, `trial`, `study`, `followup <board rosters with dates>`, `appendix <the same rosters>` (needs SLING_COUNTY_FOLDER), then `marks <calibration folder> <marked file>`. The paper's own files and tables are only read. Group totals go to `tables_2024/all_physician_types/`.

## How often are the name matches wrong?

`run_fastlink_check.R` follows `FASTLINK_PLAN.md`, written December 31, 2026 before any of its numbers. It reads the match saved by `run_npi_matching.R` (its folder goes in `SLING_MATCH_FOLDER`) and asks the CRAN package fastLink how likely each link is to be the same person. Code: `R/41_fastlink_check.R`. Tests: `test-fastlink-check.R`. It changes no link or number, and group totals go to `tables_2024/fastlink`.
