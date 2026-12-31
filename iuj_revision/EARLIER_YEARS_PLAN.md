# Sling study, 2010 to 2012: plan

Written December 28, 2026, before any 2010 to 2012 sling count was seen. The question: was sling surgery already moving away from urologists before urogynecology certification began in 2013?

**The main analysis stays 2013 to 2023.** These years are a supporting check. The results go in the paper whichever way they come out.

**Already known when this was written**

- From 2013 to 2023, slings by all physicians trained in urology fell from 5,046 to 2,103, and slings by those trained in OB/GYN barely changed (9,893 and 9,842). About half of the rise in the urogynecologist proportion came by 2015.
- A published study pooled the 2012 to 2014 surgeon files and did not report 2012 alone in the abstract we read (Stone 2017).
- In claims from 1999 to 2001, urologists performed 78.4% of slings (Anger). They still performed most through 2007 (Rogo-Gupta).

So this check is exploratory.

## Part 1: slings by specialty, 2010 to 2023

**File.** Medicare's Physician/Supplier Procedure Summary, the free public version. It adds up claims by procedure, Medicare specialty, contractor, place, and modifier. It has no physicians in it.

**What is counted.** Code 57288, billed as surgery (type of service 2), without an assistant modifier (80, 81, 82, or AS). Facility fees and assistants are separate rows and are left out. The count is submitted services, because the file has no count of allowed services, and small denied counts are hidden too.

**Groups.** Urology (Medicare specialty 34), and OB/GYN (16) with gynecologic oncology (98), as in the paper. Medicare had no specialty code for urogynecology, so urogynecologists are inside these two groups. This part therefore can't show certification.

**Hidden counts.** Medicare hides any count under 11, and most rows are small. Each hidden row is therefore between 1 and 10 slings. Everything is worked out three times, with every hidden row counted as 1, 5, or 10. The table also gives the lowest and highest proportion possible in each year. We will not try to work out a hidden count from the payment columns.

**Main number.** Urology's proportion of slings by the two groups together, each year. The yearly fall from 2010 to 2012 (before) is compared with the yearly fall from 2012 to 2015 (after).

**How we will read it**

| Yearly fall before 2013, compared with after | What the paper will say |
|---|---|
| At least half as fast, in all three versions | The shift away from urologists was already under way before certification |
| Under a quarter as fast, or no fall, in all three versions | The shift away from urologists came mainly after 2012 |
| Anything else | These data can't tell when the shift began |

If the fall after 2012 is under 0.5 points a year in any version, or the file leaves out small rows instead of showing them blank, the reading is also "can't tell". There are no confidence intervals, because these are counts of all claims and not a sample. The uncertainty comes from the hidden counts.

## Part 2: 2012 by surgeon

**File.** Medicare's first by-surgeon file, for calendar year 2012, with the same rule as later years: nothing under 11 patients. It has older column names and specialty names, which the code translates. Medicare's current catalog starts in 2013, so this file may be hard to get. If it can't be found, part 1 is still done and the paper says so.

**Groups.** The paper's own code and rosters. A surgeon counts as a urogynecologist if certified at any time, as in the paper. Nobody was certified yet in 2012, so this means "later certified".

**What is reported**

- The urogynecologist proportion, slings, and surgeons in 2012, by the paper's four groups.
- The change from 2012 to 2013, with a 95% interval from 1,000 resamples of physicians.
- The yearly change from 2012 to 2023 beside the paper's 2013 to 2023.

**How we will read it**

| Change from 2012 to 2013 | What the paper will say |
|---|---|
| Whole interval above zero | The urogynecologist proportion was already rising between 2012 and 2013 |
| Whole interval below zero | It was not rising between 2012 and 2013 |
| Interval includes zero | One earlier year can't tell |

## Checks that stop the run

- A sling count from 1 to 10 in the public specialty file, which would mean it is the restricted version.
- A specialty file whose highest possible total is below Medicare's own national total for that year (2013 to 2023), which would mean a cut-off download.
- A 2012 surgeon file with fewer than 9 million rows. Medicare says it has over 9 million.
- Any change in the paper's 1,507 physicians and 139,296 services after 2012 is added.
- A row in the 2012 file with fewer than 11 patients, or the same surgeon and place twice.

Physician counts under 11 are hidden. No name or provider number leaves the computer.

## What it can't show

- Why the shift happened. The FDA's mesh notice came in July 2011, so 2010 to 2012 already includes it. A fall before 2013 could be the notice, not specialization.
- How many slings each hidden row holds. The three versions treat hidden rows alike in every year and in both groups. If the average changed over time, or differed between urology and OB/GYN, the true trend could differ from all three. The lowest and highest possible proportions show how much room there is.
- Slings in Medicare Advantage or in younger women.
- Whether certification changed what anyone did.

## Changes

December 28, 2026, while writing the code and before any real data was used: the point on hidden rows was added to the limits above. No rule changed.

December 28, 2026, before any real data was used: the code now downloads one specialty file at a time, keeps its sling rows, and removes the file it fetched, because the drive had 36 GB free. No rule or calculation changed.

Any later change will be listed here with its date and reason.
