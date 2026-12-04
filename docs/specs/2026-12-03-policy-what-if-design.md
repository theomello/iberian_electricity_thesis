# Policy what-ifs from the estimates already in hand (design note)

**Status: draft 2026-12-03, not run.** This is a calibration, not a test. It estimates nothing new and adds no rule
that could pass or fail a result. To keep it from becoming a search for a nice number, **the scenario list, inputs and
outputs are fixed here before any scenario is computed**. Nothing outside this list is reported. It runs only on the
user's yes. Its place in the thesis: chapter 10 (policy reading), about 2,000 characters and one table, with a
pointer from chapter 9.

Terms. **E0**: low-voltage demand (households and small business). **Nested CES**: the two-margin substitution model of
`2026-11-13-nested-ces-design.md`. Its parameters are σ_U (peak against the rest of the day) and σ_L (mid hours against
the night). **Re-clearing**: recomputing the day-ahead price hour by hour on the effective supply and demand curves
with the counterfactual load put back, offers held fixed (`tou_price_effect.price_effect`). **λ**: the short-notice
share of the planned response (T1, `2026-11-19-short-notice-share-design.md`).

## Why
Enrich et al. stop at the elasticity. The thesis already has the pieces to say what that elasticity is worth as policy:
how much load each tariff design moves, what it does to the wholesale price, and who saves. The supervisor brief asks
whether the thesis goes far enough beyond the paper. This note turns the estimates into answers to three questions
a regulator would ask about the 2021 design.

## In one example
In July 2021 the 2.0TD evening (peak) energy price was about 2.2 times the night (valley) price: €234 against €107/MWh,
counting the 2021 energy price (€100.81), tolls and charges. Low-voltage demand at 20h fell about 4% against the
no-reform prediction. Question 1 asks: had the regulator doubled the log gap, so that the peak cost about 4.8 times the
night (scenario k = 2), how many more MW would have left 20h, and how much lower would the
evening wholesale price have been? The nested CES gives the MW for the new price ratio. The 2021 bid curves give the
euros for those MW.

## The scenarios (fixed list)

| | Question | What changes | Response map |
|---|---|---|---|
| **W1** | A steeper or flatter period ladder for low voltage | The 2.0TD log price gaps (peak vs valley, mid vs valley) scaled by k ∈ {0, 0.5, 1, 1.5, 2}. k = 0 means no reform and k = 1 is 2021 | (a) nested CES (σ_U, σ_L), shape only; (b) the E0 six-summer elasticity −0.116 applied to the scaled dose |
| **W2** | Low voltage as responsive as large industry | The 2021 dose unchanged; E0's elasticity replaced by large industry's (−0.15 trend null, −0.32 mean null) | the elasticity × the 2021 E0 dose |
| **W3** | Everyone on the hourly market price | All E0 load exposed to the 2021 hourly day-ahead price on top of the period ladder | same-hour response = λ × planned elasticity × Δ ln(hourly price), with λ ∈ {0.01 (point), 0.47, 0.71 (upper bounds)} |
| **W4** | Industry's share of the 2021 price effect | Re-clearing with E0's shift only, against E0 plus industry's shift | already computed: −2.39 vs −2.62 €/MWh (`2026-11-21-validity-industrial-shift-design.md`). Restated, not re-run |

Why two maps in W1. The nested CES only captures the **shape** of the day (S3 of the CES spec: it explains about 40%
of column 4; the rest is a level change). So map (a) is a lower bound and map (b), linear in the dose, an upper bound
inside the observed range. The thesis reports both and does not average them.

## Inputs (all fixed, none re-estimated)
- σ_U = 0.0725, σ_L = 0.2012 and their covariance (control "both (estimated)", 2026-11-13 control-selection run;
  `outputs/tables/tou_nested_ces_summary.csv`).
- E0 six-summer η = −0.116 and its placebo sd 0.0369 (`2026-11-18-industry-six-summer-ri-design.md`).
- Large industry −0.15 / −0.32 (`paper/numbers.tex`).
- λ̂ ≈ 0.01, λ_U 0.47 / 0.71 (T1).
- 2.0TD period prices (energy toll + charge, power term spread over the period's hours as in the industry spec), 2021
  values, `outputs/tables/tou_tariff_prices_2021.csv`.
- The sample and pipeline of the price-effect test: weekdays that are not holidays, 2021-06-01 → 2021-09-14,
  1,761 valid hours. Effective curves from `outputs/cache/step`, counterfactual no-reform E0 load from the guarded
  error cache, energy-neutral level ("neutral") as the main level and F / M as in that test.

## Outputs per scenario (the table, fixed)
1. MW moved out of the evening block (18–21h) and into the night (0–7h), mean over the window.
2. The evening and night day-ahead price change (€/MWh) and their contrast.
3. E0's wholesale cost change, Σ_h Δp_h × L_h, in € million over the window and in €/MWh.
4. W3 only: the extra evening MW from hourly exposure as a share of what the period ladder already moved.

Uncertainty: 500 draws of the response parameters from their sampling distribution (σ pair from its covariance;
η from N(−0.116, 0.0369²); industry elasticities as the two ends, not drawn), pushed through the same re-clearing.
Reported as the 5th–95th percentile. Curve uncertainty is not drawn, as in the price-effect test.

## Checks (on the machinery, not on the answer)
- **K1 Reproduction.** The pipeline fed the registered 2021 shift (not a scenario) reproduces the registered contrast
  (−2.39 E0 only, neutral) to €0.01. If not, stop and fix the code before any scenario is read.
- **K2 Anchor.** W1(b) at k = 1 equals the registered E0 shift by construction. W1(a) at k = 1 is reported beside it
  as the CES share of the estimated shift (expected about 0.4).
- **K3 Support flag.** Scenarios outside the doses seen in 2021 (W1 at k = 1.5 and 2, W2 at −0.32) are marked
  "extrapolation" in the table. Offers held fixed was checked only for the 2021 shift (T2, T3: feedback under 1%,
  worst case 7%). For larger shifts it is an assumption, and the table says so.
- **K4 Monotone.** MW moved rises with k. A failure means a code error and stops the run.

## What it can and cannot say
- **Can:** the size of the lever. For example, "doubling the ladder would have moved about X MW more and taken
  about €Y more off the evening price, if consumers respond as estimated". Also, "hourly-price exposure for everyone
  adds at most Z% to what the period ladder moved". W3 is the policy form of the thesis's core contrast.
- **Cannot:** welfare (no consumer surplus without a utility model past the CES shares; network-cost savings are not
  modelled); long-run responses (one summer); offers reacting to a larger shift.
- **Bill effects** of the period charges are transfers inside regulated revenue. They are noted in one sentence and
  not computed.

## Threats
- The CES and η come from one regime (74 days). Extrapolating to k = 2 assumes constant elasticity.
- W2 applies industry's elasticity to households and shops whose loads differ (cooking, lighting). It is a ceiling
  for the lever, not a forecast.
- W3's λ rests on industry's wind-speed instrument. Its use for E0 is an assumption, stated in the table note.

## Code and outputs
`scripts/analysis/policy_what_if.py`, importing `price_effect` and the curve and cache loaders from
`tou_price_effect.py` and `shares_nested` from `tou_ces_nested.py`. It writes
`outputs/tables/policy_what_if.csv`, and `scripts/build/paper_policy_table.py` writes `paper/tables/policy_what_if.tex`.
The script is committed before its single run. Expected run time: minutes per scenario, as the re-clearing of the
validity test.

## Amendment 2026-12-04 (before the run, after a three-lens code review)
Fixed before any scenario was computed; nothing had been run.
- **Level.** Only the energy-neutral level is reported. A scenario here is a *shape* (the CES map gives shares only),
  so the F and M levels of the price-effect test, which concern the unidentified level of the registered 2021 shift,
  have no counterpart for k ≠ 1. The "F / M as in that test" in Inputs is withdrawn. The 2021 level range stays the
  one already registered (contrast −1.7 to −2.4).
- **The CES dose.** The CES map scales the 2021 ladder in the units the σ's were estimated on (log all-in price):
  ln((T_k + E21) / (44 + E21)), T_k the 2.0TD period toll and charge (`tou_tariff_prices_2021.csv`), 44 the old flat
  2.0A toll and charge, E21 = €100.81. Peak − valley 0.784, as in the example. The first code scaled the instrument
  z instead, built at the pre-reform energy price (€61.39), which overstates the 2021 ladder by about 1.5×.
- **K1** checks both that the engine reproduces the registered function (to €0.01) and that the function still
  gives the registered −2.39 on today's data (to €0.01). Either failure stops the run.
- **W3 draws** carry the ladder's η draw as well as the hourly term (the same η in both), as in W1(b).

## Results (run 2026-12-04, `scripts/analysis/policy_what_if.py`, committed in 1750669 before the single run; outputs `outputs/tables/policy_what_if.csv`, log `policy_what_if_run.log`; table `paper/tables/policy_what_if.tex` by `scripts/build/paper_policy_table.py`)

**Checks.** K1 passes: the engine reproduces the registered function exactly (|diff| 0.0000), and today's data give
−2.387 against the registered −2.391 (within €0.01). The CES refit reproduces the selected σ's (0.07251, 0.20125).
K3: five rows flagged as extrapolation. K4: MW moved rises with k under both maps. **K2 came out at 1.19, not
the expected 0.4** (see the reading).

| Scenario | MW out of 18–21h [5–95%] | evening − night price, €/MWh [5–95%] | E0 wholesale cost, €/MWh |
|---|---|---|---|
| W1(b) elasticity map, k = 0.5 / 1 / 1.5* / 2* | 144 / 289 [133, 457] / 435 / 581 | −1.20 / −2.39 [−3.78, −1.09] / −3.60 / −4.72 | +0.05 / +0.07 / +0.04 / +0.00 |
| W1(a) nested CES map, k = 0.5 / 1 / 1.5* / 2* | 173 / 344 [322, 368] / 511 / 676 | −1.38 / −2.83 [−3.07, −2.61] / −4.14 / −5.39 | +0.06 / +0.07 / +0.03 / −0.03 |
| W2 industry's elasticity −0.15 / −0.32* | 375 / 804 | −3.14 / −6.43 | +0.06 / −0.07 |
| W3 hourly exposure, λ 0.01 / 0.47 / 0.71 | 290 / 309 / 320 | −2.40 / −2.54 / −2.58 | +0.09 / +0.10 / +0.11 |
| W4 (restated) E0 only / E0 + industry | — | −2.39 / −2.62 (industry 9% of the contrast) | — |

\* outside the doses seen in 2021. W3's extra evening MW from hourly exposure: 0.1% (λ point), 6.9% and 10.5% (upper
bounds) of the 289 MW the ladder moved.

**Reading.**
- **The lever is roughly linear.** Doubling the 2021 ladder would have moved about 580–680 MW out of the evening and
  doubled the evening-to-night price contrast to about −€4.7 to −5.4. Halving it halves both.
- **Consumers' wholesale cost barely moves at any ladder** (|Δ| ≤ €0.11/MWh). The night price rises about as much as
  the evening price falls, so the shift moves cost between hours. It does not lower it. The cost turns slightly
  negative only beyond k ≈ 2.
- **Hourly-price exposure for everyone adds little:** at most 7–10% more evening MW at the T1 upper bounds of λ,
  0.1% at the point. This is the policy form of the core contrast: the period ladder does the work, and the hourly
  price does not.
- **If low voltage were as responsive as large industry,** the same ladder would have moved 1.3× (−0.15) to 2.8×
  (−0.32) the MW.
- **K2 and the two maps (correcting the note's expectation).** Under the energy-neutral level, both maps are
  shape-only. So the "CES explains about 40%" from S3 of the CES spec, which compares an own-hour elasticity with
  column 4's level-inclusive one, does not carry over. The CES map gives 1.19× the registered shift's MW at k = 1
  (344 against 289 MW), inside the elasticity map's band. The note's framing of (a) as a lower and (b) as an upper
  bound is therefore withdrawn: they are two estimates of the same shape and agree within about 20%. The CES band
  is narrow because it carries only the σ's sampling error, not the year-to-year drift that the six-summer placebo sd
  measures. **Quote the elasticity map's band.**
- **Limits as stated in the note:** offers held fixed (checked only for the 2021 shift), constant elasticity beyond
  k = 1, W2 a ceiling and not a forecast, W3's λ taken from industry, no welfare or network-cost effects.
