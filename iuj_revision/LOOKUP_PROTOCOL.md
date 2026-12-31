# Protocol: how a surgeon is looked up

Written December 28, 2026, after the first run and before anyone was looked up. It carries out amendments 1 to 3 of NPI_MATCHING_PLAN.md. Nothing here changes a number, a file or a match.

**Version 2, the evening of December 28, 2026.** Written after the trial of 10 and before any reviewer answered a case or any other surgeon was looked up. The trial found a page that can prove identity for 9 of 10. It read each site's robots.txt but not its terms, and it met official pages whose own address holds a provider number. Version 2 settles both, and gives every case the same effort. What counts as proof has not changed. Version 1 is in `plans_kept/`.

**Version 3, December 28, 2026, 8:50 PM (Denver time).** Written on Dr. Muffly's instructions of 8:44 PM, before the other 169 surgeons were looked up and before anyone judged a case. It sets four outcomes for each match, keeps identity, specialty and certificate apart, asks for a reason for every look-up that fails, and fixes how the figures are worked out. The 179 calibration surgeons stay as drawn. Where versions differ, version 3 holds. Version 2 is in `plans_kept/`.

## Three jobs, kept apart

1. **The collector** reads `reviewer_1.csv` for the names and saves what independent pages say in `evidence.csv`. It writes no opinion and answers nothing.
2. **Two AI reviewers** each get `evidence.csv` and one sheet. Each starts fresh and never sees the other sheet, `answer_key.csv`, `cases.csv`, `split.csv`, `lookups.csv`, the ledger, `link_comparison.csv` or the points.
3. **A person** settles what the two leave open. An AI never fills in the person's sheet.

The paper will say that AI agents did jobs 1 and 2.

## What the collector may do

- Search with the name, "OB/GYN" or "urogynecology", the city and the state. Never type a provider number, a certification date or a list's ID into a search, and never build an address with one. An official page that a search finds, or that its own site links to, may be opened even if its address already holds a number.
- Before the first page of a site is used, read its robots.txt and its terms of use, once per site. Write both findings in `sites_checked.csv`, with the address of the terms and the date.
    - **Skip the site** if either one bars automated reading, copying by programs, data mining or this kind of use.
    - **Set the site aside as unclear** if its terms can't be opened, or if they allow personal use only. Use no page from it, and count it, so that a person can decide.
    - **Use the site** if its terms say nothing against this, or if it posts no terms.
- Reading terms is not accepting them. If a site asks for a click to agree, leave it.
- Give every case the same effort: at most four searches and four pages, not counting robots.txt and terms. Within that limit, go on until the saved pages show the place and at least one other fact that "How a match is judged" asks for. The 10 trial cases get the same.
- Open public pages only. No sign-in, no new account, no terms accepted, no form with personal details, and no human check worked or avoided.
- Wait at least five seconds between pages of one site, and stop at a site that refuses.
- Never use certificationmatters.org, or a state board whose notice bars this use.

## Which pages count

| Page | Can prove who it is | Can show the certificate |
|---|---|---|
| The surgeon's hospital, practice or university | Yes | Yes, if it names the certificate |
| A state medical board's license record | Yes, with school, year or full middle name | No |
| A dated program, meeting or journal page with the affiliation | Yes | Only if it says so |
| The OB/GYN board's own site | No, our list comes from it | Yes |
| NPI registry, today's or an older file, and Medicare | No, the match was made from them | No |
| A directory that copies other sources | No | No |

Older registry files may help find an earlier name or city. The finding must then stand on another page.

## What the collector saves

- **`evidence.csv`**, one row a page: the case, the page's full address, the date read, and in the collector's own words what the page says, in three parts: "Identity: ... Specialty: ... Certificate: ..." Write "not shown" where a page is silent. Describe the page and don't compare it with the listed person. If two people with the name could be mixed up, say so.
- **`lookups.csv`**, one row for each of the 179 cases, found or not: `case`, `looked_up_on`, `n_searches`, `n_pages`, `result` and `reason`. `result` is "page saved" or "nothing usable". `reason` is needed for every "nothing usable", such as: no official page found, the site refused, its terms bar this, its terms are unclear, or only copying directories.
- **`sites_checked.csv`**, one row a site: robots.txt, terms, date, decision and reason.

## How a match is judged

A case is one surgeon beside the people on the board's list who could be them. Each surgeon and listed person together are one possible match, and each gets one of four outcomes:

- **confirmed:** independent pages agree with both records on at least two facts besides the name, and one of them isn't the place. The other fact can be a middle name, a graduation or training year that fits, a named OB/GYN or urogynecology certificate, an earlier surname, or a provider number that an official page shows. Nothing contradicts it.
- **incorrect:** an independent page shows that they are two people, such as another full middle name, another degree, or years that can't fit. A match is also incorrect when another listed person is confirmed for that surgeon.
- **ambiguous:** pages that count were found, but they disagree with each other or fit more than one person.
- **insufficient evidence:** no page that counts was found, or the pages say too little.

The matching itself used the place, so the place alone never confirms a match. Ambiguous and insufficient evidence are proper outcomes and never mean that the match is wrong.

Two more answers are given for each surgeon, apart from identity and with their own source:

- **Specialty shown:** urogynecology, general OB/GYN, other, or not shown. It is what a page says the surgeon practices.
- **Certificate shown:** urogynecology, general only, or not shown. It counts only if a page names the certificate. "Not shown" never means not certified, and practicing urogynecology doesn't show a certificate.

## Who judges, and what is hidden from them

- Two AI reviewers judge every case apart. Each starts fresh and gets the two records, `evidence.csv` and this protocol. Listed people are in random order under letters.
- They aren't told whether the matching accepted, left open or changed a link, how many points it gave, what the old matching did, whether the case was drawn at random, or what the other reviewer said. They don't get `lookups.csv`.
- Where they give the same outcome, it stands. Where they differ, the match is entered as ambiguous and marked "reviewers differ" until a person settles it.
- **What can't be hidden:** the reviewers see the names, places, degrees and years that the matching also used, because those are the records being compared. A case with one listed person hints that there was one candidate. The collector has seen the whole list of cases and both records. The collector and reviewers are AI agents of the same kind, so they can share a mistake. The Mac's own session ran the matching, so it doesn't judge.

## The figures, fixed before anyone judged a case

1. **The 179 are not a simple random sample.** 100 were drawn at random from the 397 surgeons open to calibration. The rest are there because their link or group changed or the case is hard. No figure is ever given for all 179 as if they were one random sample.
2. **Precision** is the share of links accepted by the rule that are confirmed, and not incorrect. It is given for the random 100, for the changed links on their own, and once combined, with changed and unchanged links weighted by how many of each the rule accepted among all 993 surgeons.
3. **Each precision is given twice:** among settled links only, and with every ambiguous or insufficient link counted as wrong. The old matching is scored in the same way.
4. **Recall** can be estimated only in part. We give the share of confirmed matches in the random 100 that the rule accepted. That leaves out surgeons whose identity couldn't be confirmed and people whom the matching never put forward. Recall for all certified surgeons can't be estimated from these cases, so no figure is given.
5. **Coverage** is the share of cases that are settled, meaning one listed person is confirmed or every one shown is incorrect. It is given for all 179 as a plain count, and for the random 100 with an interval.
6. **Intervals** are exact 95% intervals (Clopper and Pearson). The combined figure joins the two exact intervals by the MOVER method. With fewer than 10 settled links, the count is given and no percentage.
7. **Finding a page isn't accuracy.** That a surgeon has usable evidence says nothing about whether the match is right. The trial found pages for 9 of 10 under version 1. Under version 3, which asks for the place and one other fact, 5 of those 10 hold so far.
8. **This is calibration.** It doesn't replace the sealed test of 360 links and can't make the rule pass.

### Limits, added December 29, 2026, before anyone judged a case

This adds no rule and changes none.

- **Some sites can't be used, and that may not be by chance.** In the first batch of 20 surgeons, 20 of 41 sites could be used. Nine were skipped, 6 of them because robots.txt turns AI programs away, and 12 were set aside because they refused the visit, allow personal use only or have terms that couldn't be read. Surgeons who work for organizations with such sites are less likely to have evidence.
- **What that can do to the figures.** Precision among settled links holds for everyone only if links with evidence are as often right as links without it. That can't be shown. So precision is always given a second time with every unsettled link counted as wrong, and a table shows how often a page was found for accepted and open links, changed and unchanged links, and each group.
- **Stopping early.** The cases stand in random order on the sheet, so the first ones are a random part of the 179. They still mix random and changed links and must be split the same way. A part of the 179 can't meet the definition of done.

### After the look-ups, added December 30, 2026, before anyone judged a case

All 179 cases are looked up. A page was saved for 119 of them (66%), and 60 have nothing usable: a site's terms bar the use (28), its terms are unclear or allow personal use only (18), no official page was found (11), or the site refused (3). This says how often there is evidence, never how often a match is right.

Two checks in the code were stricter than this protocol and would have stopped the judging. Both are corrected, and neither changes what counts as proof, an outcome or a figure:

- **A page that doesn't name the surgeon.** Two cases marked "nothing usable" keep pages that were read and don't name the surgeon. The code refused any page for such a case. Now the pages stay, so that the ledger shows the work, and the case stays "nothing usable".
- **A hospital whose directory is a site of its own.** The code let a main site's decision cover its directory, even when the directory was checked and cleared apart. Now the closest site's decision counts. If one site has two different decisions, or a page comes from a site marked "not used", the run stops until the record is settled.

### The person's check of 16 surgeons, added December 30, 2026, after the ledger was read

Sixteen surgeons need a person: some whose page names a urogynecology certificate though the paper counts them as general, and some on whom the two reviewers differ (counts under 11 are hidden). At Dr. Muffly's request, one more AI reviewer answers first, in a separate copy marked "AI reviewer". It doesn't see the ledger, the earlier answers or why a surgeon is on the sheet. Its answers settle nothing. A case is settled only when a person has marked the answer. Because that person sees the AI's answer first, the check is not blind, and the paper must not call it so. No figure in the ledger changes until then.

## What comes back

- **The complete ledger:** every one of the 179 cases, every possible match, both reviewers' outcomes, the final outcome, specialty, certificate, addresses, dates and reasons, and only then what the matching had decided. It has names and provider numbers, so it stays on the Mac.
- **A summary of every discrepancy,** without names or provider numbers: accepted links that are incorrect, confirmed matches that the rule left open, old links that are incorrect, certificates that differ from the assigned group, and cases where the reviewers differ.
- The stage is done only when all 179 are in the ledger with an outcome for every possible match.
- Nothing in the matching, the crosswalk or the manuscript changes without Dr. Muffly's approval.

## Order

1. A trial of 10 calibration cases by the collector alone. Done December 28, 2026.
2. The terms of the sites used in the trial. A row from a site that is skipped or set aside moves from `evidence.csv` to `evidence_not_used.csv`. Its case is looked up again within the same limits.
3. The other 169 calibration cases, in the order of the sheet, saved after every case so that a stop loses nothing.
4. The two AI reviewers, apart from each other. Then the ledger and the summary go to Dr. Muffly. A person settles what the reviewers leave open.
5. The test, only after the rule is frozen.
