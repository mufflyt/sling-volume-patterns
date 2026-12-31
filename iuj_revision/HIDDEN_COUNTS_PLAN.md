# Hidden counts: three added checks

Written December 31, 2026, after every result in version 27 was known and before any number below was calculated. These checks are exploratory. The main analysis and the paper stay as they are until Tyler decides.

**Why.** Medicare hides any count under 11. Our national figure treats each hidden count as 1, 5 or 10 slings, and our surgeon files leave out a surgeon with fewer than 11 sling patients. Both leave open how much of the change is real.

**Where the ideas come from.** Checks 1 and 2 adapt public code (MIT licenses) from Kurland and others, "Where Did the Spine Surgery Go?" (doi 10.5281/zenodo.23134875), and Farahati and Rahimian (Medicare debridement). Check 3 uses an idea from akibr/medicare-access-project; no code was copied.

**A change from December 28.** The plan for 2010 to 2012 said we would not work out hidden counts from the payment columns. Check 1 now does that, for group totals only. No single hidden count is shown, saved for sharing, or reported.

## Check 1. National files: estimate the hidden counts from payments

**File.** Medicare's Physician/Supplier Procedure Summary, public version, code 57288. When a count is hidden, the row still shows what Medicare paid.

**Method.** Surgeons' own rows only, as before. Within a year and specialty (urology; OB/GYN with gynecologic oncology), the average payment for each sling comes from the rows that show a count. A hidden count is its payment divided by that average, and never under 1 or over 10. A hidden row without a payment gets the average of the others in its group.

**Is the estimate good enough?** It must pass both tests:

1. On rows that show 11 to 20 slings, pretend the count is hidden. The estimated total must be within 20% of the true total in each specialty, all years together.
2. Over every row of the file, facility fees and assistants included, the estimated total must be 90% to 115% of Medicare's own national total in every year from 2013 to 2024. Ours counts submitted services and Medicare's counts allowed ones, so ours should be a little higher.

If either fails, the paper keeps 1, 5 and 10, and says that payments could not settle it. A year in which over 5% of the hidden rows lack a payment is left out.

**Reported.** Slings by each specialty, urologists' proportion, and the average hidden count in each specialty, by year. The last one tests a weak point named in Appendix 16: that hidden counts are of similar size in both specialties.

**Reading of 2010 to 2012.** The same rule as in the December 28 plan: if the yearly fall before 2013 is at least half as fast as the fall from 2012 to 2015, the shift was already under way.

## Check 2. National files: add 2024 and 2025

The same counts for two more years, with 1, 5 and 10 and with the estimate. The 2025 file came out in August 2026. Medicare's national total for 2025 is not out, so test 2 above can't be done for that year. The study period stays 2013 to 2023.

## Check 3. Generalists still billing: was there room for a hidden sling?

**Who.** The 398 generalists of the follow-up. The 232 who billed Medicare in 2022 or 2023 without an observed sling are the question. The 78 with an observed sling test the method.

**Method.** Medicare's file by provider totals all of a doctor's services and allowed amounts, hidden ones included. The file by service shows only the services that aren't hidden. The difference is everything hidden for that doctor and year. The most slings that could be hidden is the smaller of two numbers: the hidden services, and the hidden allowed amount divided by a low price for a sling. The low price is half of the 5th percentile of the average allowed amount for a sling that year, because Medicare pays half when a sling is not the main operation. Drug services are left out where Medicare gives a total without them.

**Is the limit right?** For the 78, their sling rows are treated as hidden. The limit must then be at least their true number of slings in 99% of doctor-years. If not, nothing is reported.

**Reading.** A doctor with a limit of zero in both years had no hidden sling. A doctor with a higher limit may have had one or none: the limit is not an estimate. If most have room, this check can't tell who stopped, and we will say so.

**Reported.** How many of the 232 had no room, room for 1 to 10, or room for more, and the median limit. Groups of 1 to 10 doctors are hidden.

## The last-year rule on documented retirements

Our rule takes the last year in Medicare's billing or prescribing files. It is tried on 7 doctors whose retirement in 2014 to 2023 was confirmed on December 31, 2026 at a public source and who are in the billing files of the isochrones list. The gap is the retirement year minus the last year. With 7 doctors it can show a gross fault, not accuracy. Only the median and range are given.

## What none of this can show

- Slings paid by Medicare Advantage.
- Which surgeons did the hidden slings.
- Whether a doctor in check 3 did a sling.

## Changes

December 31, 2026, before any sling payment was read: the estimate was tried on real 2025 wound debridement counts, which are public and have no slings. The hidden counts averaged about 2, and on rows that showed 11 to 20 the estimate came to 76% to 94% of the true count. It can therefore run low, and test 1 may fail for slings. No rule was changed.

Any later change will be listed here with its date and reason.
