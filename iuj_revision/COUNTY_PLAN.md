# Did Medicare Advantage grow more where generalists practice? Plan

Written December 30, 2026, before any county figure was linked to a surgeon. It follows `MEDICARE_ADVANTAGE_PLAN.md`.

**Already known when this was written.** The rise is 16.4 points. If urogynecologists' patients were at the national 52% in Medicare Advantage in 2023, generalists' patients would have to be at 60.8% (95% CI 56.6 to 64.7) or 63.6% (59.7 to 67.0), depending on the loss assumed, to create the whole rise. That is a gap of 8.8 points, or 4.6 at the lowest limit. In 2023, 53% of people in metropolitan areas and 40% in rural areas were in these plans (KFF). So this check is exploratory. Nobody has seen its results.

**The question.** Did enrollment grow more in the counties where generalists did slings in 2013 than in the counties where urogynecologists did?

## Files, all free and public

- Medicare's "MA State/County Penetration" files for July 2013 and July 2023 (cms.gov): people eligible for Medicare and people enrolled in Medicare Advantage, by county.
- The Census Bureau's 2020 file that links ZIP code areas to counties (census.gov).
- The practice ZIP code of each surgeon in Medicare's own 2013 file, which is already on the study computer.

## How a surgeon is placed

1. By practice ZIP code in 2013, in the county that holds the largest part of the ZIP code area's land.
2. Some hospitals have a ZIP code of their own that is not an area. They get the average of the areas that share its first three digits.
3. A county without a figure in both years, such as one whose code changed, gets its state's figure.
4. Anyone still not placed is left out. The run stops if that is more than 5% of the patients of either group.

Surgeons stay in their 2013 county for both years, so moves don't affect the answer.

## What it gives

1. **Main number: the gap from counties.** For each county, the proportion of people outside these plans in 2023 divided by that in 2013. We average it over surgeons, weighted by their 2013 sling patients, for generalists and for urogynecologists. The two averages turn into a gap in points at the 52% level, on the same scale as the 8.8 points above. An average is used, not a median, because the gap it is compared with is an average.
2. The enrollment in 2013 and 2023 and the change, for each of the four groups, with the median and quartiles of the change.
3. The rise that would follow if each surgeon lost patients in line with their own county, at the two overall losses already used (31.4% and 14.7%), beside the same loss for everyone (37.6% and 16.8% of the rise).
4. Among 2013 surgeons, the median growth in enrollment for those no longer listed in 2023 minus those still listed, separately for generalists and urogynecologists. If enrollment removed surgeons from the files, it should be higher for those no longer listed.

Intervals are 95%, from 1,000 resamples of physicians, seed 57288.

## How we will read the main number

| Interval | What it means |
|---|---|
| Wholly under 4.6 points | Counties differ by less than the gap needed. Where generalists practice does not explain the rise |
| Wholly above 8.8 points | Counties alone differ by enough to create the whole rise |
| Anything else | The counties can't settle it |

## Checks before the result is used

- 1,507 physicians, 139,296 services, a rise of 16.4 points, and 37.6% and 16.8% with equal losses, or the run stops.
- The county files must add up to a national share of 25% to 33% in 2013 and 45% to 56% in 2023.
- No table holds a physician count, a ZIP code, a county, a name, or a provider number.

## What it can't show

A county figure covers everyone with Medicare, men and women, not a surgeon's own patients. Two surgeons in the same county can have very different patients, and plans can steer women to some specialists. So a small gap would rule out location only. It would not rule out Medicare Advantage.

## Correction after the first try

December 30, 2026, 3:20 PM. The first run stopped while reading the July 2013 file, before any result. One county in Puerto Rico lists more people enrolled than eligible (4,683 of 4,035), and the July 2023 file has three such rows, in Puerto Rico and the Virgin Islands. A county with 100% or more enrolled now counts as having no figure, so rule 3 applies: its surgeons get the figure of its state or territory. If more than 10 of a file's counties are like this, the run still stops. Nothing else changed.

## Added to the same run: a grid of unequal losses

Added December 30, 2026, also before it was run. `MEDICARE_ADVANTAGE_PLAN.md` tried three differences at two losses. This grid removes 0% to 70% of urogynecologists' patients and 0% to 70% of generalists' patients, in steps of 5, at random as in the main way, and gives the percentage of the 16.4 points that each pair would create. It is for a heat map. It adds no new reading: it shows which pairs reach 100%. It uses the surgeons listed in 2013 and needs no county.
