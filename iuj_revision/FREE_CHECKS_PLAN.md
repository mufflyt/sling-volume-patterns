# Three checks on the sling study: plan

Written December 28, 2026, before any of the three checks was run. The question for all three is whether Medicare slings really moved to urogynecologists between 2013 and 2023, and why.

**Already known when this was written:** the proportion performed by urogynecologists rose from 58.6% in 2013 to 75.0% in 2023 (16.4 percentage points). About half of the rise came by 2015. Yearly surgeon counts, services, and median volumes by specialty, yearly national totals, the follow-up of physicians seen in 2013 or 2014, and a split of the change in services into surgeon counts and volume were also known. So these checks are exploratory, not planned from the start. Nobody has seen their results.

**The same for all three**

- Physicians, years, and groups are those of the paper: 1,507 physicians and 139,296 services from 2013 to 2023. The run stops if it finds other totals.
- Urogynecologists are everyone certified by either board. The other groups are general urologists and general OB/GYNs. The few physicians with a minimally invasive surgery designation count with the general OB/GYNs.
- Physician counts under 11 are hidden, except the number of matching errors found in check 3, which comes from the boards' public pages. No name or provider number leaves the computer.
- Intervals are 95%, from 1,000 resamples of physicians.
- The results go in the paper whichever way they come out.

## Check 1: could the 11-patient cut-off create the rise by itself?

Medicare lists a surgeon only with 11 or more sling patients in a year. If every surgeon lost the same proportion of patients, those near 11 would drop out of the files, and they are more often generalists. The urogynecologist proportion would then rise although nobody changed what they do.

**What "the same loss" means.** Two versions:

1. National sling patients: 29,458 in 2013 and 20,212 in 2023, or 31.4% fewer. This is the main version. It is also the more favorable one to the cut-off, because it counts surgeons who really stopped as part of a loss that everybody shared.
2. Women with fee-for-service Part B: 18.35 million in 2013 and 15.65 million in 2023, or 14.7% fewer.

**Three ways to work it out**, each starting from the surgeons seen in 2013:

1. **Remove patients at random (main way).** Each patient of each surgeon is kept with the same probability. The expected number of slings by surgeons who still have 11 or more patients is calculated exactly.
2. **Fit the whole range of volumes.** A negative binomial distribution, cut at 11, is fitted to each group. Its mean is then reduced by the same proportion for every group. This allows some surgeons to move up as well as down from year to year.
3. **Raise the 2013 cut-off.** Count only 2013 surgeons who had enough patients to stay at 11 after the loss, for example 17 or more after a 31.4% loss.

The result is the rise the cut-off alone would give, as a percentage of the 16.4 points seen. We also report the loss that would be needed to give the whole rise.

**How we will read it** (main version and main way):

| Part of the rise that the cut-off alone would give | What the paper will say |
|---|---|
| Whole interval under 25% | The cut-off explains little of the rise |
| Whole interval above 75% | The cut-off could explain most of the rise |
| Anything else | The cut-off could explain part of the rise, with the number |

If the first two ways give different answers, the paper will give both. The third way is shown only as an upper limit (see the changes at the end).

**What it can't show.** It assumes the loss was the same for every group. If generalists lost more patients to Medicare Advantage than urogynecologists did, the cut-off would explain more than this shows.

## Check 2: where did the rise come from?

Each surgeon's share of the 16.4 points is calculated and added up, so the parts give the total exactly. For each group the parts are:

- **No longer observed:** in the 2013 file and not in the 2023 file. This is not the same as retired. They may have fallen under 11 patients.
- **Newly observed:** in the 2023 file and not in the 2013 file.
- **Observed in both years:** did more or fewer slings.
- **Changed group:** counted in another group in the later year.

The method: with U the urogynecologists' slings, N all slings, and p the proportion U/N, a surgeon who adds u to U and n to N contributes the average of (u - p2013 × n)/N2023 and (u - p2023 × n)/N2013. These contributions add up to p2023 - p2013.

**Three versions**

1. 2013 against 2023, final certification counted in every year. This is the paper's definition and the main version.
2. 2013 and 2014 together against 2022 and 2023 together, because surgeons near 11 patients drop in and out.
3. As version 1, but OB/GYNs count as urogynecologists only from the year they were certified. The start is 2014, because the first certificates were issued in 2013. The part "changed group" then shows generalists who became certified. The paper's own roster still decides who is certified, and other rosters give only the date. This version is read only if at least 90% of OB/GYN-trained urogynecologists have a date. There are no dates for the urology board, so those physicians count as certified throughout.

**How we will read it.** The paper will name a part as the main source only if it is more than half of the rise and its interval excludes zero. Otherwise it will say that no single part explains most of the rise.

**What it can't show.** Why a surgeon left, or whether certification changed what anyone did.

## Check 3: is the board matching right?

**Sample.** 100 physicians drawn at random from the 1,507: 25 from each of the four groups (urogynecologists trained in OB/GYN or in urology, general urologists, general OB/GYNs). The random seed is 57288.

**Look-up.** Two people work separately. Each gets a list in a different order with the name, city, state, and Medicare specialty. The list does not show our group or that a physician is on a board's roster. For each physician they use the boards' own public look-up pages and record:

- whether the person was found (yes or no)
- whether they were ever certified in urogynecology, under any of its names, including a certificate that has ended (yes, no, or unclear)
- the board and the year

Where they disagree or are unsure, they look again together and write down one answer. Whoever built the matching should not be one of the two.

**Results**

- Agreement between the two, with Cohen's kappa.
- The percentage of physicians our matching put in the wrong place, by group, with exact intervals.
- The rise corrected for those errors, assuming errors were as common in 2013 as in 2023 and at every volume.

**What 100 can show.** If no error is found among 25, the true rate could still be as high as 13.7%. Among 50 it could be 7.1%, and among 100, 3.6%.

**How we will read it.** If the corrected rise has an interval above zero, the paper will say that matching errors don't explain the rise. If more than 5 of 50 urogynecologists, or more than 5 of 50 generalists, are in the wrong place, the matching will be repaired and the main analysis rerun before anything is submitted.

## Order

1. Post this plan with its date.
2. Run checks 1 and 2 on a small trial, then in full.
3. Draw the sample, do the look-ups, and run check 3.

## Changes

- December 28, 2026, while testing the code and before any real data was used: the third way of check 1 became an upper limit only. On made-up data where the cut-off was the whole cause of the rise, the first two ways gave about 100% to 140% of it, but the third gave 129% to 196%. It drops everyone just under the raised cut-off, although some of them would still be listed by chance. The same day, the exception for the number of matching errors was added.
- December 28, 2026, after the first full run of checks 1 and 2: the code named only the first part that was over half of the rise. Because the parts offset each other, three were. It now names all of them, largest first. The rule and the numbers did not change.

Any later change will be listed here with its date and reason.
