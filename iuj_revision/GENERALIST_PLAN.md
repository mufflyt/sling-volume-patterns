# Which generalists keep doing slings? Plan fixed December 26, 2026, before any result

Exploratory analysis for the sling manuscript.

## Who and what
- Baseline: general urologists and general OB/GYNs, never certified in urogynecology, with at least 11 Medicare sling patients in 2013 or 2014.
- Kept: visible again (at least 11 Medicare sling patients) in 2022 or 2023. Two years are used because surgeons near 11 drop in and out.
- "Not visible" is not "stopped". A surgeon may have fallen below 11, moved to Medicare Advantage patients or a hospital billing number, or retired.

## Characteristics
| Characteristic | Source | Definition |
|---|---|---|
| Age, by proxy | Medicare's archived doctor files, 2014 onward | Years since medical school graduation in 2013, per 10 years |
| Sex | Medicare claims file if the column is there, otherwise the same doctor files | Female or male as recorded |
| Rural | Medicare claims file, practice ZIP at baseline | RUCA code 4 or higher |
| Specialty | Study classification | Urology or OB/GYN |
| Sling volume | Medicare claims file | Mean yearly count, 2013 to 2014 |

## Analysis
1. Risk ratios for being kept (Poisson, robust standard errors): each characteristic alone, then beside baseline volume and specialty.
2. All five together only if at least 50 physicians have the rarer outcome.
3. Second view with more events: for each year to 2021, seen again within two years, adjusted for that year's volume.
4. Sensitivity: kept defined as visible in 2023 itself.
5. Description only: generalists beside urogynecologists in 2022 to 2023.

## Rules
- If a characteristic is known 10 or more points more often in one group, its risk ratios are marked as not to be read, and so is the joint model.
- Counts under 11 physicians are hidden, with a second cell hidden where needed. No physician is listed.
- Three characteristics are tested (age, sex, rural). Intervals matter more than P values.

## What about 400 physicians can show
Smallest risk ratio likely to be detected (80% power, 5% two-sided):

| Kept overall | 10% have the trait | 20% | 40% |
|---|---|---|---|
| 15% | 2.5 | 2.0 | 1.8 |
| 25% | 1.9 | 1.7 | 1.5 |
| 35% | 1.7 | 1.5 | 1.4 |

Smaller differences would be missed, so "no difference found" will not mean "no difference".

# Part 2: did the others leave practice, or only do fewer slings?

Added December 26, 2026, still before any result.

## Sources
Medicare's yearly totals for every doctor, 2013 to 2023, already on the study drive and opened read-only: all Part B billing (by provider), all Part D prescribing (by provider) and billing by service code.

## Definitions
Each baseline generalist gets one status from 2022 and 2023:

| Status | Rule |
|---|---|
| Slings still visible | 11 or more Medicare sling patients in either year |
| Billing Medicare, slings not visible | In the Part B file in either year |
| Prescribing only | Not in Part B, but in the Part D file in either year |
| No Medicare activity | In neither file in both years |

- Two silent years count as "no Medicare activity". One year (2023) and three years (2021 to 2023) are reported beside it.
- For each surgeon without visible slings, the same three states are also counted 1 to 5 years after the last visible sling.
- Part D includes Medicare Advantage drug plans, so prescribing shows surgeons whose patients moved to Medicare Advantage. Part B does not.

## Also reported
- The last visible sling count. From 11 to 14, losing a few patients is enough to disappear.
- Change in all Medicare patients, 2013 to 2014 against 2022 to 2023, among those still billing.
- Kinds of work, from listed codes: prolapse repair, bulking, urodynamics, cystoscopy and others.
- Part 1's risk ratios again, only among surgeons still billing Medicare. This separates "who keeps doing slings" from "who retired", which matters most for age.
- Ended NPIs, if that table is there, as an outside check. The separate retirement project is not used to set status, because it already draws on Medicare billing.

## Safeguards
- The run stops unless every year has exactly one table and at least 99% of surgeons with a visible sling appear in that year's billing file. Otherwise a gap in the data would look like retirement.
- Physician counts under 11 are hidden.

## What it cannot show
- "No Medicare activity" is not proof of retirement. A surgeon may see only younger patients, have opted out of Medicare, or bill another way.
- "Slings not visible" means fewer than 11 Medicare sling patients in each year. It cannot separate a few slings from none.

# Part 3: is the loss of generalists particular to slings?

Added December 26, 2026, still before any result. The idea comes from Huang et al., Urology 2026;207:66-70, who followed the share of all early-career urologists doing each procedure, and set incontinence and prolapse surgery beside bladder treatments. Only that paper's abstract was read.

## What it adds
- **A denominator.** The paper counts sling surgeons. This counts them as a share of all active general urologists and general OB/GYNs, so fewer surgeons can be told apart from fewer physicians.
- **A comparison.** The 11-patient rule and the move to Medicare Advantage affect every procedure. If the same physicians kept doing other procedures while slings fell, those two causes alone are a weaker explanation.

## Definitions
- Active: in Medicare's yearly Part B file as Urology or Obstetrics & Gynecology, 2013 to 2023.
- Urogynecology: on either certification roster, or classified so in the study, in every year. All others are general urologists or general OB/GYNs.
- Doing a procedure: at least 11 Medicare patients for one of its codes in one place of service that year.
- Procedures: sling, prolapse repair, urethral bulking, bladder botulinum toxin, sacral nerve stimulation, cystoscopy, hysterectomy.

## Analysis
1. Yearly change in the share of active physicians doing each procedure: modified Poisson with a 2020 indicator, errors clustered by physician. Repeated with adjustment for each physician's total Medicare patients.
2. Main comparison: the yearly change for slings divided by the yearly change for each other procedure, within general urology and within general OB/GYN. Below 1 means slings fell faster.
3. Description: the urogynecology share of services for each procedure.

## Rules
- A procedure is modeled only with at least 100 visible physician-years across at least 8 years.
- The interpretation is fixed now. Slings falling like prolapse repair but faster than bladder treatments and cystoscopy would fit a shift of pelvic floor surgery to urogynecologists. All procedures falling alike would point to Medicare billing or the workforce instead.
- Huang's Spearman correlation is not copied. With 11 yearly points it shows only that a line goes up or down.
- Counts under 11 are hidden.

## What it cannot show
- It is not proof that certification caused the change. Certificates and the 2011 mesh notice came together, and there are no Medicare physician files before 2012 to compare with.
- Botulinum toxin for the bladder was new in 2013, so its rise is partly a new drug. Cystoscopy is the steadier comparison.
- Bladder treatments and cystoscopy in urology include men.

# Part 4: is that loss unusual? The same tracing for urogynecologists

Added December 27, 2026, before any result for urogynecologists. It is exploratory and post hoc: the generalist results (78 of 398 visible again, 232 billing without visible slings, 31 prescribing only, 57 with no Medicare activity) were already known when this was written.

## Definitions
- Baseline, later years and the four statuses are the ones in Part 2.
- Urogynecologists: classified by the study as trained in obstetrics-gynecology or in urology, with at least 11 Medicare sling patients in 2013 or 2014.
- Each physician is counted once. Anyone placed in both groups in 2013 and 2014 stays with the generalists, where they were already counted. A physician whose group changes later stays in the baseline group, and the number is reported. The 10 physicians with a minimally invasive surgery designation stay out, as before.
- Every baseline urogynecologist must be found in the billing files as in Part 2, and the 398 generalists must come out exactly as before. Otherwise the run stops.

## Two reasons a raw comparison would mislead
1. **Starting volume.** Urogynecologists start with more slings, so the same loss of patients is less likely to take them under 11. Results are shown within bands of baseline volume (11 to 14, 15 to 19, 20 to 29, 30 or more) and as risk ratios adjusted for volume with a flexible curve.
2. **Later certification.** The study applies eventual certification to every year. Someone certified in 2018 counts as a urogynecologist in 2013 and had to stay in practice to be certified. This favors urogynecologists. A second comparison keeps only those already certified by the end of 2014.

## Analysis
Risk ratios, urogynecologists against generalists, from Poisson regression with robust standard errors, for three outcomes:
- slings visible again in 2022 or 2023 (the main outcome)
- slings visible again, among physicians still billing Medicare
- no Medicare activity in 2022 and 2023

Each is fitted without adjustment, adjusted for baseline volume, and adjusted for volume, years since graduation and sex. Four comparisons: everyone; trained in obstetrics-gynecology only; trained in urology only; and certified by 2014, trained in obstetrics-gynecology. Sensitivity: visible in 2023 itself.

## The certification dates
The rosters with dates did not reproduce the paper's certification-timed share within one point, so that series stays out. Here the paper's own roster still decides who is a urogynecologist, and another roster supplies only the date. The check is read only if at least 90% of baseline urogynecologists trained in obstetrics-gynecology have a date. There are no dates for the urology pathway.

## Reading, fixed now
- The loss of generalists is called larger than expected only if the volume-adjusted interval for the main outcome lies above 1.
- If that interval includes 1, the text will say that starting volume may explain the difference.
- If the certified-by-2014 comparison cannot be read, or its interval includes 1, the text will say that later certification may explain part of the difference.
- A model needs at least 10 physicians with the rarer outcome for each of its terms. Counts under 11 are hidden.

## What it cannot show
It does not show that certification keeps surgeons doing slings. Surgeons who like this work are the ones who get certified.

# Part 5: does being seen in one or both starting years explain it?

Added December 27, 2026, after the results of Part 4 and before any result on starting years. It is exploratory and post hoc. The question came from an outside review of the tracing.

## Why it matters
Someone whose slings show in both 2013 and 2014 does them more steadily than someone who shows once. If more urogynecologists showed in both years, that alone could make them more likely to show again in 2022 or 2023.

## Definitions
- The people, groups, starting volume and outcome are the ones in Part 4. Nobody is added or dropped.
- Years seen: 1 or 2, counting 2013 and 2014 whatever group the physician was in that year.

## Analysis
Risk ratios for slings visible again, urogynecologists against generalists, for everyone and for those certified by 2014 and trained in obstetrics-gynecology:
1. Adjusted for starting volume, as already reported.
2. The same, also adjusted for years seen.
3. Only physicians seen in both years, adjusted for starting volume.
4. Models 2 and 3 with years since graduation and sex.

Counts by group and years seen are shown too, with counts under 11 hidden. The run stops unless the 398 generalists and the main ratio, 2.38 (1.92 to 2.96), come out as reported.

## Reading, fixed now
- If the intervals of models 2 and 3 both lie above 1 for everyone, the text will say that the difference remains after accounting for the starting years.
- Otherwise the text will say that steadier sling work at the start may explain part of the difference.
- The numbers go in the paper either way.

## What it cannot show
Years seen is another mark of volume near the 11-patient limit, not of skill or commitment. It does not turn the comparison into evidence that certification causes anything.

# Part 6: the same follow-up for four types of surgeon

Added December 28, 2026, on Tyler's request to separate general urologists from general OB/GYNs and to split urogynecologists by training. It is exploratory and post hoc. The four group counts (213 of 351, 40 of 93, 39 of 244, 39 of 154) and the two ratios within a specialty (2.03 and 2.22) were already known.

## Definitions
- People, starting volume, starting years and outcome are the ones in Parts 4 and 5. Nobody is added or dropped.
- Urogynecologists, OB/GYN-trained or urology-trained: by the board that certified them. A urologist with fellowship training but no certification is a general urologist.
- There are no certification dates for the urology group, so "certified by 2014" stays OB/GYN only.

## Analysis
1. Slings visible again by starting volume band and by one or both starting years, for the four groups.
2. One model with four groups, OB/GYN-trained urogynecologists as the reference: not adjusted, adjusted for starting volume, also for years seen, and only physicians seen in both years.
3. Last visible count (11 to 14, or 15 and more) of generalists who still bill, by specialty.
4. Other work of the same generalists, by specialty.
5. Generalists in each specialty: years since graduation and starting volume only. With 39 outcomes each, the five-characteristic model isn't possible.

The run stops unless the 398 generalists, the main ratio and the four group counts come out as reported.

6. Urogynecologists in the Medicare files in 2023, and how many had visible slings, with the groups of the paper's figures. "In the files" means a row in Medicare's yearly file of physicians and other practitioners, listed as an OB/GYN or a urologist.

## One definition of a urogynecologist
The figures count someone on the OB/GYN board's list only when Medicare lists that person as an OB/GYN in the year. The comparison of procedures counted everyone on either board's list. That is why it shows 398 urogynecologists with slings in 2023 and the figures show 394 (339 and 55). Number 6 uses the rule of the figures.

## Hiding small counts
The combined counts are already public. A count under 11 in one specialty is therefore hidden in both, and a second row is hidden when one alone could be worked out. Billing status of urogynecologists is not split by training, because one count is under 11.

## Reading, fixed now
- The two within-specialty ratios stay the main comparison, whatever the four-group model shows.
- A group with fewer than 10 outcomes, or fewer than 10 of the rarer outcome for each model term, gets no estimate.
- The combined proportion performed by urogynecologists stays the primary outcome of the paper.
