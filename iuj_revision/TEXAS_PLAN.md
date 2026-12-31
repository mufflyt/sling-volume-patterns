# Sling study, Texas outpatient surgery records: plan

Written December 29, 2026, before any Texas sling count was seen. The question: **do surgeons who fall below Medicare's line of 11 patients stop doing slings, or do they still do a few?**

The main analysis stays Medicare, 2013 to 2023. Texas is a supporting check, for the appendix. The results are reported whichever way they come out.

**Already known when this was written**

- In Medicare, general urologists with at least 11 sling patients fell from 211 in 2013 to 55 in 2023. The paper says that some may still do slings at low volume or for younger women.
- Only the documentation for the Texas files was read, not the files.

## The data

**File.** The Texas Outpatient Surgical and Radiological Procedure Public Use Data File, free from the fourth quarter of 2009 through the fourth quarter of 2018. Each row is one visit to a hospital or surgery center. It has the procedure codes, an age group, the patient's sex, the insurer, and a code in place of the surgeon's name.

**What it adds.** Every insurer, every age, and no 11-patient line.

**What it can't do**

- **It has no names or specialties.** Its terms forbid trying to learn who a surgeon is, so nothing is matched to board records. Urogynecologists can't be told apart.
- **It hides some surgeons too.** The surgeon's code is hidden when fewer than five surgeons at a facility did that kind of procedure. That falls mostly on small facilities, where low-volume surgeons may work. This is the biggest risk to the check.
- It leaves out some rural facilities, offices, and other states.
- It ends in 2018.

**What is counted.** Visits with code 57288 in any of the 25 procedure fields. Visits by men are left out. The year is the year of the service. A file can hold late visits from the quarter before, so all files are read before any year is counted. Late visits for 2018 would be in a file that isn't free, so comparisons end with 2017.

## Two gates, before any answer

| Gate | Rule | If it fails |
|---|---|---|
| Enough surgeons shown | At least 60% of slings have a surgeon's code in every year from 2010 to 2017 | Stop. Report only the percentage shown. No answer goes in the paper |
| Codes last | Of surgeons with at least 20 visits in a year, at least 70% have the same code the next year, for every pair of years | Question 1 isn't answered. Questions 2 and 3 use single years, so they go ahead |

The documentation calls the code "uniform" but never says that it stays the same. The field's name also changes between 2013 and 2016, so the second gate matters.

## Question 1: did they stop, or do fewer?

Take surgeons with at least 11 slings in 2010 or in 2011. In 2016 and 2017, place each by their better year: 11 or more, 1 to 10, none but still operating, or code not seen. **Main number:** of those no longer at 11 or more, the percentage who still did 1 to 10, with a 95% interval.

| Whole interval | What the paper will say |
|---|---|
| Above 50% | In Texas, most surgeons who fell below 11 still did some slings, so Medicare's files overstate how many stopped |
| Below 25% | In Texas, most surgeons who fell below 11 had no recorded slings, so falling below the line usually meant stopping |
| Anything else | Texas can't settle it |

A surgeon whose code is hidden at a small facility looks as if they stopped. So the "below 25%" reading also needs at least 80% of slings to have a code in 2016 and 2017.

## Question 2: how much do low-volume surgeons do?

For each year, the number of surgeons with 1 to 10, 11 to 24, and 25 or more slings, and the percentage of slings each group did. The same table counts only traditional Medicare patients, to show how many of these surgeons Medicare's files would hide. This is descriptive, with no pass or fail.

## Question 3: did slings also move away from urologists here?

A surgeon's type is inferred from their other visits, over all years:

- **Works like a urologist:** at least 20% of patients are men.
- **Works like a gynecologist:** under 2% are men, and at least one operation on the uterus (codes 58100 to 58579).
- **Unclear:** everyone else, or fewer than 20 visits.

This is a guess at the kind of practice, not a specialty. Urologists who see mostly women will be unclear or misplaced. **Main number:** the urologist-like percentage of slings by the two clear types, 2010 compared with 2017, with a 95% interval from 1,000 resamples of surgeons. It is also shown for women under 65 and women 65 or older.

| Change from 2010 to 2017 | What the paper will say |
|---|---|
| Whole interval below zero, and still a fall if every unclear surgeon counts as a urologist, or as a gynecologist | In Texas, slings also moved away from surgeons who practice like urologists |
| Whole interval above zero | Texas doesn't show the shift |
| Anything else | Texas can't settle it |

## Checks that stop the run

- A file without the expected columns.
- Under 2 million visits in a quarter, which would mean a cut-off download. The documentation gives 2.9 million for early 2013.
- The same quarter's file read twice.

## Rules for the files

- **The state's terms are accepted by Tyler, in person,** before any download. They allow only totals to be published. Breaking them carries a fine of up to $10,000 and can be a crime.
- The files stay on the Mac. They never go to Dropbox, GitHub, or anyone outside your organization, and the code refuses a folder that is shared online.
- Only group totals leave the Mac, and every count under 11 is hidden.
- The paper cites the file in the state's own words.
- No result changes the manuscript without Tyler's approval.

## Steps

1. `check` reads the first rows of each file for its columns. It shows no counts.
2. `trial` needs only two quarters, the earliest and the latest. It shows only the percentage of slings with a code. If that is under 60%, stop there.
3. `full` reads every quarter, applies the gates, then answers the questions.

**Space.** Each quarter's main file is 1.1 to 1.8 GB unzipped, so files are read one at a time. The code keeps a small summary and removes only the copy that it unzipped itself.
