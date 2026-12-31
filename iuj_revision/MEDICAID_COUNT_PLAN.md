# Are there enough slings and surgeons in the Medicaid file? Fixed December 27, 2026, before any count

A first look only. Nothing goes into the paper from this step.

## The file
HHS's Medicaid Provider Spending release of February 9, 2026: 238,015,729 rows, January 2018 to December 2024, fee-for-service, managed care and CHIP. One row is a billing number, a servicing number, a procedure code and a month. It is opened read-only.

## What it is expected to drop
Tyler's earlier notes (midwifery and mysterymedicaid repositories) say that a row is left out below 12 claim lines and 12 patients. The count tests that: it reports the smallest claims and patients, for slings and for the whole file. A surgeon with fewer than 12 Medicaid slings in a month would not appear in that month at all.

## What is counted
- Code 57288, by year: rows, claims, servicing numbers, billing numbers, people, organizations and surgeons.
- A surgeon is a person in the paper's cohort, on a urogynecology roster, or with an OB/GYN or urology taxonomy in NPPES.
- Surgeons in the paper's 1,507 are shown by specialty group (their latest one). All others are new.
- Physician assistants, nurses, surgery centers and hospitals are counted apart, so one operation is not taken for two.

## Rule for "enough"
At least 100 different surgeons in all, and at least 30 in every year. Below that, the file cannot describe who does Medicaid slings.

## What it cannot show
- Patients are counted by month, so adding months counts some women twice. The sums are not numbers of patients.
- The file has no modifiers. A surgeon who assisted looks like a surgeon who operated.
- A hospital may bill under a different number than the surgeon's group, so facility rows cannot be matched to surgeons.
- November and December 2024 are incomplete (states report late).
- A surgeon who is missing may still do Medicaid slings.
