# Small business (3.0TD) on the CNMC tariff data, if it arrives (proposal)

**Status: draft 2026-12-03, not registered.** It becomes binding when the user confirms and this file is committed,
**before any CNMC file is opened**. Nothing below has been computed. It follows the closed season-mirror design
(`2026-11-23-small-business-season-mirror-design.md`: S2 failed, η_MDE 0.415 > 0.15). That design failed because
small business is only about 28% of E0, so households drowned it. The CNMC request
(filed 2026-11-24, registry entry 20260300000100402424, answer due about 2026-12-24, extendable to about 2027-01-24)
may give a **3.0 series of its own**, which removes that dilution. This file fixes, before the data are seen, what
will be done with each form the answer can take.

Terms. **3.0A / 3.0TD**: the low-voltage tariff for contracted power above 15 kW (small business), before and after
1 June 2021. **E0**: measured demand below 1 kV (ESIOS 1201), about 69% 2.0TD and 31% 3.0TD by energy. **CNMC**: the
Spanish energy regulator. **SINCRO**: its settlement system, the source of the request. **MDE**: minimum detectable
effect. **η_MDE**: the MDE written as an elasticity to the regulated period price.

## In one example
Take a shop on 3.0A in July 2019. On a Sunday its dearest period (P1) was 11–15h, the same as on a weekday. From June
2021, 3.0TD makes the whole weekend the cheapest period (P6). So on a Sunday in July 2021, 12h went from the dearest
period to the cheapest: two steps down. In January, the old P1 was 18–22h, so it is the evening hour that fell two
steps. If shops respond, their own Sunday load should move toward midday in summer and toward the evening in winter,
relative to the same months in normal years. In E0 this mirror was too faint to see (households are 72% of the load).
In a 3.0-only hourly series it is the whole signal.

## The three forms the answer can take, and what each allows (fixed now)

| Form | What arrives | What is done |
|---|---|---|
| **H** | Hourly energy by toll, with at least four clean pre-reform summers (2014–2019) and 2021 | The season-mirror test, run on the 3.0 series itself (below). |
| **M** | Monthly energy by toll and **period** only | **No response estimate.** Reason in the next paragraph. The data are used as weights and descriptions only. |
| **N** | Nothing, a refusal, or anything after **2027-01-15** | The thesis states the gap: "small business not identified; tariff-level data requested from the CNMC". No other route is opened. |

**Why form M identifies nothing.** The old and new periods are different hour blocks. Old 3.0A P3 is 0–8h every day. New
3.0TD P6 is 0–8h on weekdays **plus every hour of the weekend**. A rise in P6's share in 2021 is therefore what you
would see from the redefinition alone, with no change in behaviour. Turning period energy into hours needs 3.0's
hourly profile, which exists only from 2024 (ESIOS 2532). Using it would assume the answer (that the 2024 shape is
the no-reform shape). So form M yields: (i) the monthly 3.0 share of low-voltage energy for 2014–2020, which replaces
the 2024–26 mix in any description; (ii) supply points by toll for 2014–2020, reported beside the replication as a
per-customer description, with no rule and no re-run of the area panel. Neither is used to compute or re-judge any
response.

**Mixed answers.** If hourly data come for only some years, form H applies only if the placebo set below has at least
four summers. Otherwise the answer is treated as form M.

## Form H: data checks (gate, before anything else)
- **H0 Identity.** For each month from January 2021, the hourly 3.0 series summed to the month is within ±3% of the
  CNMC bulletin's published monthly 3.0TD energy (IS/DE/012/24, 012/25). For each month of 2014–2020, the hourly
  3.0A series is within ±3% of the CNMC monthly-by-period total, if both arrive. *Fails in a year:* that year leaves.
- **H1 Coverage.** At least 99% of the hours of the used months, per year. *Fails:* that year leaves.
- **H2 Clock.** The hour label (local, UTC, start or end of hour) is read from the file's documentation. If it is not
  stated, the series is matched to E0 hour by hour in 2019, and the lag with the highest correlation is used,
  recorded **before** step zero runs. The 23- and 25-hour days are dropped, as in the earlier designs.
- **H3 Seal.** The step-zero script keeps rows only up to 2020-02-29, asserted on the filtered frame.
- **H4 Scope.** If the series mixes 3.0A with 3.1A (high-voltage, under 450 kW) before 2021, it is used only if the
  file separates them. 3.1A had a different calendar (its old periods ran Monday to Friday). *Not separated:* form H
  becomes form M.

## Form H: the statistic (the season mirror, unchanged, on the 3.0 series)
Everything follows `2026-11-23-small-business-season-mirror-design.md` §"Years and months" and §"The statistic", with
three changes only:
1. **Outcome.** s(d,h) = 100 × L3(d,h) / mean of L3 over the day, with L3 the CNMC hourly 3.0 energy, in place of E0.
2. **No dilution weight.** w = 1, because the series is 3.0 only. β3 = b_R − null directly.
3. **s̄_B** is the 3.0 series' own mean hour share in the identifying cells, in the placebo years.

Months: June–September and January–February. Treated year R = 2021 (June–September 2021, January–February 2022).
Placebo years 2014–2019 (those that pass H0–H1), S ≤ 6. Rank coding D(c), the three legs (main: non-working days,
hours 11–14 and 18–21; secondary: working days without 18–21h; description: working days, all hours), the dose d̄
(0.215 per step on non-working days, from the Z1 power terms already read) and the inference (mean null, trend null,
rank, MDE = (t_{S−1, 0.95} + t_{S−1, 0.80}) · s · √(1 + 1/S)) are as registered there.

**Why this is not a rescue of the closed design.** The closed design stopped because its data could not reach the bar.
This design uses different data and the same bar, statistic, months and rules. Nothing about the response was seen in
the closed design (the treated year was never computed).

## Form H: step zero (placebo years only; gate)
- **Z0 Noise.** sd of the placebo b_Y on the main leg, its MDE, and η_MDE = (MDE / s̄_B) / d̄.
- **Z1 Gate: η_MDE ≤ 0.15** (the bar of every calendar design). *Fails:* closed; the treated year is never computed.
  The thesis reports the MDE as the bound that this data can reach.
- **Z2 Households-in-disguise check (reported, no rule).** The correlation of the 3.0 series' placebo hour shares with
  E0's in the same cells. A correlation above 0.95 is flagged, because it would mean the "3.0" series is mostly a
  rescaled E0.
- **Z1 passes:** stop and ask the user before the estimation runs.

## Form H: estimation rules (registered now; run only after Z1 passes and the user says yes)
As in the season-mirror design's estimation rules, applied to the 3.0 series. In short (the earlier file is the full
text where they differ, except where noted):
- **E1 Detection (primary).** Main leg: b_R − m in the predicted direction (the shop follows the old P1: summer
  midday and winter evening shares rise on weekends), mean-null one-sided p ≤ 0.05.
- **E2 Rank.** b_R beyond every placebo year.
- **E3 Trend null.** One-sided p ≤ 0.10.
- **E4 Not one year.** Leaving out each placebo year, the mean-null p ≤ 0.10.
- **E5 Both seasons.** The summer and winter halves of the main leg each move in the predicted direction.
- **E6 Working-day leg.** The secondary leg has the predicted sign (no p rule; it is noisier by construction).
- **E7 Price shape.** Adding the cell's mean wholesale price share (REN ES series, through UTC) keeps the sign and
  stays inside the main 95% interval.
- **Reported, no rule:** the elasticity equivalent (x / s̄_B) / d̄; persistence 2022–2024 as description (the
  `2026-11-23-firm-calendar-persistence-design.md` statistic, if hourly data cover those years), with no rule
  because it was not pre-registered with a gate.

Failed rules are recorded and kept. No other month, leg, coding, control or dose is tried after a failure.

## What each outcome means (the most severe failure decides)
- **Form N or M:** small business not identified; stated as such in chapter 7.
- **H0–H4 shrink S below 4, or Z1 fails:** not identified; the MDE is the bound.
- **E1–E7 pass:** small business responded to the period calendar; reported beside medium firms (−0.025) and large
  industry, with the elasticity equivalent. It fills the one empty row of the headline table.
- **E1 or E2 fails:** no detected response; the prediction interval is the bound.
- **E3 or E4 fails with E1, E2 passing:** rests on a drift or one year; not reported as an estimate.
- **E5 fails:** one season only; not reported as a calendar response.
- **Significantly the other way:** sign failure, no estimate.

## Threats
- **Self-consumption.** Rooftop solar on shops grew from 2019 and lowers measured midday load. That works against
  the summer-midday leg. The winter-evening half of E5 does not share it.
- **COVID and 2020.** 2020 is not used. Summer 2021 still had capacity limits in hospitality in some regions, which
  would also move weekend load. That is why E5 asks for both seasons and the winter half falls in January–February 2022.
- **What the CNMC series measures.** Settlement data can be partly estimated (profiled) for small meters before full
  smart-meter roll-out. If the documentation says 3.0A hourly values before 2019 are profiled, those years leave the
  placebo set before step zero, and the rule for S applies.

## Timing
Answer in hand by 2027-01-15: H0–H4 and step zero within two days, then the user's yes, then one estimation run.
Later than that: form N, whatever the content, because chapter 7 is drafted by then.

## Code and outputs (to write after this file is committed and the data are in hand)
`scripts/fetch/parse_cnmc_tariff_energy.py` (raw files under `data/cnmc/raw/`, never modified; parquet under
`data/cnmc/`), `scripts/analysis/sb_cnmc_step0.py` (H0–H4, Z0–Z2), `scripts/analysis/sb_cnmc_estimate.py` (E1–E7).
Outputs `outputs/tables/sb_cnmc_*.csv`. The step-zero and estimation scripts reuse the statistic and inference
functions of `sb_season_mirror_step0.py`, with the outcome series as a parameter.
