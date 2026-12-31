# Plan: how often are the name matches wrong? A fastLink estimate

Written December 31, 2026, before any result was seen. Later changes go in the list at the end.

## The question

The paper links obstetrician-gynecologists in Medicare's files to the board's list by name. How many of those links are probably wrong, and would it change the result?

## What this is, and isn't

It is an estimate from a statistical model (Enamorado, Fifield, and Imai, 2019; R package fastLink, version 0.6.1). It is not proof about any one surgeon, and it doesn't replace the look-ups by people. It reads files already saved by the matching run of December 28 and changes no link, cohort, or number.

It covers the obstetrician-gynecologists in that run (993 surgeons). It doesn't cover the urology board's list, or the few surgeons added when every physician type was included.

## The method

1. Every surgeon is paired with every person on the board's list who shares a surname: a current or former surname, or one part of a double surname. fastLink then judges pairs with the same surname, so a match that rests on the surname alone earns nothing.
2. Each pair is compared on four clues: first name (same or its usual short form, same first letter, different); middle initial (same, different); place (same city, same state, neither), counting any place the surgeon has used; and time from medical school graduation to general certification (4 to 16 years, or not). A clue missing on either side is treated as missing. Degree isn't used, because fastLink assumes that a clue agrees more often in right pairs than in wrong ones by a clear margin, and almost everyone on the list has an MD. If a clue with three levels breaks that rule, its middle level is merged: the same first letter then counts as a different name, and the same state as the same place.
3. fastLink learns from the pairs themselves how often each clue agrees in right pairs and in wrong ones, and gives each pair the chance that it is the same person.
4. One surgeon can be only one person on the list. The chances of a surgeon's candidates are therefore made to add up to at most 1, with the rest for "nobody on the list".

Nothing that the study measures is a clue: no billing, slings, specialty group, or certificate in urogynecology.

## What is reported

1. Of the paper's links, the number and proportion expected to be wrong: the sum of (1 minus the chance) over the links. A link whose names share no surname can't be judged and is counted apart.
2. How often fastLink's best candidate is another person than the paper's, and how often that would change the surgeon's group.
3. The number of surgeons counted as general who are expected to be certified, and the reverse.
4. The rise in the urogynecologists' proportion from 2013 to 2023 when every surgeon's group is drawn 2,000 times from these chances: the median and the middle 95%. The interval shows uncertainty about the links only.
5. The chance fastLink gives to the links that people have confirmed or rejected, as a check on fastLink itself.

Four versions are shown: the main one; surnames shared by 20 or more people on the list judged apart from rarer ones; without the middle initial; and with a model that lets the clues depend on each other.

## How it will be read

| Finding | What it means |
|---|---|
| At most 2% of links expected to be wrong in every version, and the rise within 1 point of the paper's | The model finds no sign that wrong links explain the result. The paper can say so, as an estimate |
| Between 2% and 10%, or versions that disagree | The estimate is reported with its range. It stays a limitation |
| More than 10%, or the rise moves by more than 1 point | It is shown to Dr. Muffly first, and the links are looked at again before the paper says anything |
| Confirmed links get a median chance under 0.9 | fastLink doesn't work well on these clues, and its estimate isn't used |

Whatever the finding, the paper changes only after Dr. Muffly has seen it. Counts of physicians from 1 to 10 are hidden. Names, provider numbers, and the chance for each surgeon are neither saved nor shown.

## Changes

None yet.
