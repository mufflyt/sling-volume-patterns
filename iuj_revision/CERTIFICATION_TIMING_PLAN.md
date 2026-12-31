# Does the result depend on when a surgeon counts as a urogynecologist? Plan

Written December 30, 2026, after a review asked us to stop counting surgeons as urogynecologists before they were certified. Written before any of the results below were seen.

**The problem.** The paper counts a surgeon as a urogynecologist in every year if either board ever certified them. Someone certified in 2018 counts in 2013 too.

**Already known.** The rise from 2013 to 2023 is 16.4 points. From 2014 to 2023 it is 11.2 points, or 14.4 when OB/GYNs count only from their certification year. An earlier version of that series was 46.3% in 2013 and 74.2% in 2023. For the follow-up in OB/GYN, the risk ratio is 2.0 (95% CI 1.5 to 2.7), or 2.1 (1.6 to 2.7) with only those certified by 2014.

## Why the certification year can't simply replace the main analysis

Both boards gave their first certificates in 2013. If a surgeon counts only from the first full year after certification, the proportion is 0% in 2013. It then jumps as the boards certify surgeons who were already doing this work. For urology, 143 passed in 2013, 70 in 2014 and 70 in 2015: 76% of all certified through 2024. That jump is paperwork, not a change in who operates. So the dated versions start late enough to leave most of it out, and the paper's definition is shown beside them.

## Three rules

1. **Certified in any year.** The paper's rule.
2. **From the calendar year of certification.**
3. **From the first full calendar year after certification.**

Before that, a certified OB/GYN counts as a general OB/GYN and a certified urologist as a general urologist.

## Unknown years

About 93% of the 630 OB/GYNs have a year. None of the 151 urologists do. A year is never made up and then treated as known. Each dated rule is run three ways:

- **Earliest:** every unknown year is 2013.
- **Drawn:** OB/GYNs draw from the known OB/GYN years; urologists draw from the yearly national totals of urology's certificates (`inputs/urology_certificates_by_year.csv`). A new draw is made for each of the 1,000 resamples, so the interval includes this uncertainty.
- **Latest:** they were never certified during the study. This is an extreme, not a likely value.

If the urology board gives us the years, they go in through `SLING_UROLOGY_YEARS`, a file with the columns `npi` and `cert_year`, and replace the unknown ones.

## What it gives

1. The proportion each year under every rule.
2. The change to 2023 from 2014, 2015 and 2016. **The change from 2016 is the main number**, because most first certificates were out by the end of 2015.
3. The sources of the change from 2016 by type of surgeon, including those who changed group, with the earliest and latest years.
4. **The follow-up in OB/GYN by status at the end of 2014**: certified by then, or not. Those certified later move to "not certified". Surgeons with an unknown year are left out, then counted as certified, then as not certified. The volume adjustment is the same as in the paper. Urology can't be done without years.

Intervals are 95%, from 1,000 resamples of physicians, seed 57288. For the follow-up they are robust, as in the paper.

## How we will read it

| Result | What the paper will say |
|---|---|
| The change from 2016 is above 0, with its interval, in all seven versions | The increase after 2016 doesn't depend on when surgeons are counted |
| In every version but the latest years | It holds unless most unknown years are late |
| Anything else | The increase after 2016 depends on when surgeons are counted |

For the follow-up: if the lower limit is above 1 in all three ways, the difference doesn't come from counting later certificates. Otherwise, later certification may explain part of it.

The paper's main analysis changes only if Tyler decides it, whatever the result.

## Checks before the result is used

- 1,507 physicians, 139,296 services, the rise of 16.4 points, and the follow-up ratio 2.0 (1.5 to 2.7), or the run stops.
- At least 90% of certified OB/GYNs have a year, or the run stops.
- No table holds a name, a provider number or a count under 11.

## What it can't show

Whether certification changed what anyone did, lapsed or restored certificates, or fellowship training without certification. A surgeon missing from the boards' lists still counts as a generalist.
