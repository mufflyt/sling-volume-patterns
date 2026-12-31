# Plan: a validation run of better matching to the OB/GYN board's list

Version 2, December 28, 2026, after Dr. Muffly's review of version 1 the same day. The code of version 1 never ran on real data, so every rule below was set before any new match was seen. Version 1 is kept in `plans_kept/`. Later changes go in the list at the end.

## What this run is, and isn't

It is an isolated, read-only validation. It reads the study's files and writes only to its own new folders. It replaces no crosswalk, cohort, database or manuscript number. Versions 9 and 10 of the manuscript stay as they are. When it ends, the findings are reported and the work stops for Dr. Muffly's review.

Precision comes before coverage: a link left open is better than a wrong one.

## Questions

1. How often is each matching right, old and new, when people check it against independent sources?
2. Which physicians would change, and what would that do to the services counted each year?

Question 1 alone decides which matching is used.

## Before anything is matched: freeze

The run records the size and SHA-256 checksum of the board's list, both crosswalks, the cohort, the NPI registry file, Medicare's doctor files, every code file, this plan and manuscript versions 9 and 10. The large Medicare database is opened read-only, and its size and date are recorded. The old links are copied to a private file with its own checksum. When the run ends, the files are checked again, and a difference stops the report.

## Who is matched

Every physician in the cohort whom Medicare lists as an OB/GYN or gynecologic oncologist in any year. The surgeon's NPI is known. The question is which person on the board's list the surgeon is. Urologists keep the urology board's list in this run. ABU_VALIDATION_PROTOCOL.md covers that list.

## How candidates are found

By name only, after removing accents, punctuation, degrees and Jr. or III: the same name, a former surname, one part of a double surname (four letters or more), or a common short first name or a middle name used as a first name. State is never required.

## Points

Points are the base-2 logarithm of how much more often a clue is seen in a right pair than in a wrong one. They are provisional.

**Wrong pairs** are now the difficult ones: people on the board's list with the same first and last name but different board numbers (about 1,250 shared names, each name counted once). Some of these may be one person listed twice, which makes the wrong pairs look more alike and the points smaller. That errs toward caution.

**Right pairs** have no independently verified set yet. Three possible test sets in the isochrones project were looked at and not used. None records an independent source, and one, `matching_gold_standard.csv`, isn't real: 90 of its 100 NPIs fail the NPI check digit. The old links are not treated as correct. The right-pair rates below are therefore assumptions, set low, until people have verified the calibration sample.

| Clue | Result | Right pairs, assumed | Wrong pairs | Points |
|---|---|---|---|---|
| Name | The only person on the list with this name | | | 5.0 |
| Name | Others have the same name | | | 5.0 minus the base-2 logarithm of how many |
| Name | Former surname, double surname or other first name | | | 2.0 |
| Place | Same city and state | 55% | 6% for one place, taken as 12% because surgeons have several | 2.2 |
| Place | Same state, another city | 35% | 9% for one place, taken as 17% | 1.0 |
| Place | No state in common | 10% | 84% for one place, taken as 71% | -2.8 |
| Graduation | 4 to 16 years before OB/GYN certification | 95% | About 30%, and 46% when the state is the same | 1.0 |
| Graduation | More than 16 years before | | | -3.9 |
| Graduation | 3 years before or less, or after | | | -3.6, blocks acceptance |
| NPI issued in 2008 or later, if graduation is unknown | 0 to 9 years before certification | | | 0 |
| The same | Any other gap | | | -2.7, blocks acceptance |
| Degree | MD on both or DO on both | | 91% | 0.1 |
| Degree | MD against DO | | 9% | -6.5, blocks acceptance |
| Middle name | The same full middle name | 90% | 12% | 2.9 |
| Middle initial | The same initial only | 95% | 20% | 2.2 |
| Middle initial | Differs | | 80% | -4.2, blocks acceptance |
| Jr., Sr. or III | Differs | | | -4.2, blocks acceptance |

What changed from version 1, and why:

- **State and city are one clue.** They used to add up to 4.9 points. Same-name people in the same state often share the city too, so the two aren't independent.
- **Graduation earns less.** Among same-name people in the same state it fits 46% of the time, so place and graduation overlap.
- **An NPI's year can only speak against a match.** It is a check that the dates are plausible, not proof of who someone is.
- **MD against DO** counts only when both readings are reliable. If the surgeon's own sources disagree, the degree is unknown.
- **The date is the general OB/GYN certification for everyone.** On the list, no urogynecologist's date equals the subspecialty date, and the median gap is seven years. The code treats a date as unknown if it is on or after the subspecialty date. The date is present for all 1,204 urogynecologists but for 82% of general OB/GYNs, so general OB/GYNs are more often left open. The report shows this.

**Not used:** sex (guessed from the first name on the list), medical school (not on the list), and anything the study measures: billing, slings, prescribing, specialty group or the certificate. The code refuses a clue table that has them.

## The rule

A link is **matched** only if all of these hold:

1. **A clue from outside the name agrees.** The place agrees, or graduation fits and the middle name or initial agrees too. A unique name alone is never enough.
2. The best candidate has at least 6.6 points, about 99 to 1.
3. It is at least 6.6 points ahead of the next candidate.
4. Nothing blocks acceptance.
5. No other surgeon claims the same person.
6. After the match, the registry shows an OB/GYN specialty. This check comes last, earns no points and doesn't use billing or slings.

Otherwise the link is **for review** if a candidate has 0 points or more, and **unresolved** if none does. Unresolved never means "not certified". Only a person who looked on the boards' own sites can record **confirmed not certified**.

Two entries on the list count as one person only if the first name, full middle name, surname, suffix, certification date, city and state are all the same. Otherwise they stay two, and the tie goes to review.

## Checking by people

Two people work apart, each with a sheet in another order. The sheet shows the surgeon's NPI, names, places, degree and graduation year beside the listed people. It doesn't show our decision, the points, the certificate, why the case is there or which link is old. They look on the boards' public pages and at least one more source, such as a hospital page or a state license. The registry, Medicare's files and our copy of the board's list don't count as sources, because the match was made from them. They note the source for every case. A third person settles differences.

| Sample | Who |
|---|---|
| Every changed link | A different person than before, a newly accepted link, an old link that is no longer accepted, and every change of group |
| Every open case that matters | Review cases where a candidate is certified in urogynecology |
| Validation | 300 accepted links drawn at random, unchanged ones included, or all of them if there are fewer |
| Calibration | 100 surgeons drawn at random from everyone, matched or not, and kept out of the validation sample |

The calibration sample gives the first verified rates for the points. If the points change, the matching runs again with a new date in the list below, and the validation sample then tests it.

## The standard, set in advance

The new matching can replace the old one only if, among the 300 or more validated links, the one-sided 95% upper limit of the share that are wrong is at most 1%, and its precision isn't lower than the old matching's. With 300 links this means no error at all. With one error, 473 are needed. "Unclear" answers count as wrong in a second calculation, and both are shown.

If the standard isn't met, the cause is found, the rule is changed in writing, and a new sample is drawn.

**The 16.4 points play no part.** The matching with the better verified accuracy becomes the main analysis even if the conclusion changes. The limits of 1 and 3 points in version 1 are withdrawn.

## What will be reported

1. The checksums.
2. How many links are matched, for review or unresolved, and why, beside how complete the clues are.
3. Old against new: the same person, another person, new link, old link no longer accepted.
4. A table of old group by new group.
5. Services each year by physicians whose group changes or is now open.
6. The lowest and highest possible rise.
7. After the checks: precision of both matchings with exact 95% intervals, by group too, agreement between the two people, and verified rates for each clue.
8. How each sampled table was made. A private ledger holds every candidate, clue, point and reason.

Counts of physicians under 11 are hidden. Names, NPIs, the ledger and the sheets stay on the Mac.

## The lowest and highest rise

Counting every open physician as a urogynecologist, then none, doesn't give the limits, because some did more of their slings early and others late. Each open physician is therefore one or the other in every year. That physician's share of all services in 2023 minus the share in 2013 is what they add to the rise if certified. The highest rise counts only the open physicians who would add to it, and the lowest only those who would take from it. Two sets are shown: open physicians with a possible certified match, and every open physician. The second is wide on purpose.

These limits cover open links. They don't cover an accepted link that is wrong, which is what the checks by people are for.

## Limits

- Tests on made-up data show that the code does what this plan says. They don't show how accurate it is on real physicians.
- The points are provisional until the calibration sample is verified.
- The board's list may lack certified people.

## Software tests on made-up data

These test the code, not real accuracy. In three made-up lists of 6,000 people and 900 surgeons, at most 1 in 600 accepted links was wrong, and 76% to 79% of the listed surgeons were matched without a person. Version 1 matched 90% to 93%, so the price of the stricter rule is more open links. Names alone were wrong 14% to 15% of the time.

## Changes

**Amendment 1, December 28, 2026, 5:12 PM (Cayman time), before the run on real data had started and before any result was seen.** It follows Dr. Muffly's second review. The rules, points and code of the run do not change. What changes is how the links are checked afterward. Where this amendment differs from the text above, the amendment holds.

1. **Fixed sample and standard.** The held-out sample is 300 accepted links, or all of them if there are fewer. It passes only with no wrong link. The sample is never enlarged to pass. The sentence above that 473 links are needed after one error is withdrawn: one error means the matching fails this test.
2. **Calibration first, held-out links later.** Only the 100 calibration surgeons, the changed links and the difficult same-name cases are looked up at first. The points are then set for good and dated here.
3. **The held-out sample is drawn after that,** from the links that the final rule accepts, leaving out everyone looked up before. The sample that the first run draws is not opened and is discarded, because the final rule may accept other links.
4. **A new sample after any change.** If the points or the rule change after the held-out answers are seen, those answers count as calibration from then on, and a new held-out sample is drawn from physicians not looked up before.
5. **Links looked up because they changed** never count toward precision. They are reported on their own.
6. **Who looks things up.** One AI agent collects the evidence for a surgeon from independent sources, with the address, the date and what the page says. Two AI reviewers then decide apart from each other, and neither sees the other's answer, our decision or the points. A person settles every disagreement and every unclear case, and also checks 50 cases on which the reviewers agree, drawn at random. If the person finds one of those 50 wrong, a person checks all of them. The paper will say that AI reviewers did this work. They are not described as two independent people.
7. **What counts as independent.** An institution's own page, a board's public record, a state medical board's record or a dated professional source. The NPI registry, Medicare's files and our copy of the board's list are never enough, because the match was made from them. A site whose terms bar this use is not used.
8. **Reported apart from each other:** precision, the share accepted, the open cases, and what the open cases could mean for each group.

**Amendment 2, December 28, 2026, 5:16 PM (Cayman time), also before the run on real data had started.** It completes amendment 1.

1. **Links that cannot be settled.** The held-out sample is 360 accepted links, drawn once: 300 plus a fifth more, because some look-ups will not settle a link. The rule passes only if at least 300 of the 360 are settled and none of the settled links is wrong. With fewer than 300 settled, the answer is "not shown", which is not a pass. If the rule accepts fewer than 360 links that nobody has looked up, all of them are used. Nothing is added later. We also report precision with every unsettled link counted as wrong.
2. **What this test can do.** If one accepted link in 1,000 is really wrong, a sample of 300 passes about 74 times in 100. If one in 100 is wrong, it passes about 5 times in 100. A failed test is possible for a good rule, and we accept that because a wrong link is worse than a missed one.
3. **Records from the isochrones project.** None of them counts toward the held-out sample. Some can be looked up again as calibration or difficult cases:
   - Strategy 20 sample 1: 326 links checked by fixed rules, not by people. Of the 291 called correct, 264 rest on the name being unique, which our rule does not accept as proof.
   - Strategy 20 sample 2: 310 links. 129 were called correct, 127 of them because the city agreed, and our matching uses the city too. Only 2 rest on a license number.
   - The errors found there (88 in the full list) were found by degree, dates and state. Our matching uses the same clues, so these links can test that a rule works but cannot measure how often the clues appear.
   - The 280 replacement numbers were set by rules from the registry and Medicare. The list of physicians is only on the external drive.
   - 71 named subspecialists have a source address each, about retirement. The other 150 of the 221 "hand-adjudicated" records have no source in the repository.
   - The 62 same-name cases were set aside for a decision and all are still marked pending.
   - The director list (292 of 311 linked) has not been seen yet. The 22 confirmed on an institution's page are the most useful.
   - matching_gold_standard.csv and gold_npi_regression.csv hold made-up numbers and are not used for anything.
4. **Where the look-ups run.** Names stay on the Mac. A search uses only the name, specialty, city and state. Each finding is saved with its address, date and a short note of what the page says. The first look-ups are the calibration cases, and only after Dr. Muffly has read the first result.

**Amendment 3, December 28, 2026, 5:28 PM (Cayman time), also before the run on real data had started.** It changes how the held-out sample is protected, and replaces items 2, 3 and 5 of amendment 1.

1. **The surgeons for the test are set aside before anyone is looked up.** 60 in 100 surgeons are drawn at random and reserved. Nobody looks them up, changed links included, until the points are fixed. Under amendment 1 every changed link was looked up first, so the test would have held only the easier, unchanged links and made the matching look better than it is.
2. **Calibration uses the other 40 in 100:** 100 surgeons drawn at random, plus every changed link and difficult case among them.
3. **Then the rule is frozen.** The code saves the points, the limits and a checksum. If the points changed, the matching first runs again for everyone, with the same surgeons still reserved, and the first run is kept.
4. **Then the test is drawn:** 360 accepted links among the reserved surgeons, or all if there are fewer. The changed links and difficult cases among the reserved surgeons are looked up at the same time. Changed links count toward precision only if they were drawn.
5. **The board's own site can show a certificate but can't prove the match,** because our copy of the list comes from there. Every yes or no needs at least one other source with its address.
6. **If a person overturns any of the 50 agreed cases, a person looks up all the others.** Difficult cases for a person are mixed with agreed ones, and the sheet doesn't say which is which.
7. **The code enforces this order.** It refuses to draw the test before the rule is frozen, and refuses to score it if the rule has changed.
8. **A gap in the first run's records.** Its list of checksums leaves out the files in the R folder. The package is fixed, so the rule it used is known and its checksum is in inputs/earlier_packages.csv. Later runs record every file.

**Record of the first run, December 28, 2026, finished 6:55 PM (Cayman time).** Nothing was changed because of it: no rule, point, limit, cohort or manuscript number.

- The inputs were unchanged from start to finish, and the old matching gave the paper's 16.4 points again.
- Of 993 OB/GYN surgeons, the rule accepted 719 (72.4%), left 165 for review and could not resolve 109.
- Of the 826 old links, 658 were kept and 168 are no longer accepted. None now points to another person. There are 61 new links.
- 38 general OB/GYNs became urogynecologists and no urogynecologist became a general OB/GYN. 131 of the 630 earlier urogynecologists are now open.
- The rise is 16.6 points with the settled links changed and the open ones as before. If the open links with a possible certified match could go either way, it lies between 12.1 and 23.2 points. If every open link could, it lies between 3.8 and 26.6. These limits leave out accepted links that are wrong and the urology board's list.
- No accuracy has been measured yet, so nothing here says which matching is better.
- The same-name rates came out as the plan had them.
- LOOKUP_PROTOCOL.md, written after this run, says how the look-ups are done.
