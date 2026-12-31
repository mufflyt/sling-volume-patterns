# Could Medicare Advantage explain the rise? Plan

Written December 30, 2026, before this check was run. It extends check 1 of FREE_CHECKS_PLAN.md.

**Already known when this was written:** the urogynecologist proportion rose by 16.4 points from 2013 to 2023. If every surgeon had lost the same proportion of patients, Medicare's 11-patient cut-off alone would have given 37.6% of that rise with a 31.4% loss and 16.8% with a 14.7% loss. An equal loss of 70% would have been needed for the whole rise. Observed general urologists fell from 211 to 55. So this check is exploratory. Nobody has seen its results.

**The question.** The files leave out patients in Medicare Advantage, which grew from 30% of eligible patients in 2013 to 52% in 2023 (MedPAC, data book, July 2024). If generalists' patients moved to these plans more often than urogynecologists' patients did, generalists could drop under 11 patients without doing fewer slings. How large would that difference have to be to create the whole rise?

**What we have and don't have.** No free file shows how many Medicare Advantage patients each surgeon treats. This check can't say what the difference was. It says how large it would have to be.

## How it is worked out

Everything starts from the surgeons listed in 2013. Urogynecologists lose one proportion of patients and generalists lose a larger one. We calculate the services that would still be listed, with 11 or more patients, and the urogynecologist proportion among them.

- **Loss for urogynecologists:** 14.7% (the fall in women with fee-for-service Part B, which is the direct effect of enrollment) and 31.4% (the fall in national sling patients, which also includes slings that were no longer done).
- **Medicare Advantage shares in 2023:** urogynecologists' patients are taken at the national 52%. Generalists' patients are taken at 52%, 65%, and 72%, a difference of 0, 13, and 20 points. Both start at 30%. A generalist then keeps (1 - generalist share) / (1 - 0.52) times what a urogynecologist keeps.
- **Why 13 points is the main version:** it is the difference between metropolitan (53%) and rural (40%) areas in 2023, the widest that KFF reports by type of area. Twenty points is an extreme.
- **Three ways,** as in check 1: remove patients at random (main), a distribution fitted to each group, and a higher 2013 cut-off (an upper limit only).

## What it gives

1. The rise each difference would create, as a percentage of the 16.4 points.
2. The loss generalists would need for the whole rise, and the Medicare Advantage share that this means for their patients in 2023. This is also given with no loss at all for urogynecologists, which is the smallest loss that could do it.
3. For each of the four groups, the change in patients that would explain its own change in listed services. If enrollment were the whole cause, general urologists and general OB/GYNs should need similar losses, unless their patients chose plans differently.

Intervals are 95%, from 1,000 resamples of physicians, seed 57288.

## How we will read it

For each loss, with the 13-point difference and the main way:

| Part of the rise that would be created | What the paper will say |
|---|---|
| Whole interval under 25% | Medicare Advantage would explain little of the rise |
| Whole interval above 75% | Medicare Advantage could explain most of the rise |
| Anything else | Medicare Advantage could explain part of the rise, with the number |

These percentages include the part that an equal loss would give. The paper will also give the share that generalists' patients would need for the whole rise, whichever way it comes out. If the first two ways give different readings, it will give both.

## Checks before the result is used

- The run stops unless it finds 1,507 physicians, 139,296 services, and a rise of 16.4 points.
- With no difference between the groups, it must give the 37.6% and 16.8% already in the paper.
- No table holds a physician count, a name, or a provider number.

## What it can't show

It treats every generalist as losing the same proportion of patients. Losses that fell on a few surgeons would act differently. It also ignores surgeons who were under 11 patients in 2013, except in the fitted way.
