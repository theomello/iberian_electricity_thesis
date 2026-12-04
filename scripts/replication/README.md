# R replication of the thesis's headline estimates

`thesis_core.R` rebuilds, in R, the numbers chapters 6 and 7 of the thesis stand on. It starts from the parsed data
files (the output of the Python fetchers) and redoes the data work and the estimation itself, without reading any
panel, error file or cache that Python built. Every step carries a short plain-language explanation in the script.

```bash
Rscript scripts/replication/thesis_core.R
```

Runtime: about 6 minutes on a 4-core laptop. It writes `outputs/tables/thesis_core_R.csv` with the R value, the Python value and the
gap for every headline number, and prints the same table.

## What a reviewer needs

- R ≥ 4.3 with `arrow`, `data.table`, `glmnet`, `fixest` (and `parallel`, part of base R).
- The parsed data below, produced by the Python fetchers (`scripts/fetch/`; see `docs/data-reference/scripts.md`):

| File | Content | Fetcher |
|---|---|---|
| `data/esios/esios_{1001,1013,1201–1207,1216–1218,1876}.parquet` | Spanish demand by group; PVPC price (1013, 1001); regulated charge (1876) | `fetch_esios_spain.py` |
| `data/ren/ren_production_15min.parquet` | Portuguese consumption, 15 minutes | `fetch_ren_portugal.py` |
| `data/weather/temperature_population_hourly.parquet` | city temperatures, Spain and Portugal | `fetch_population_temperature.py` |
| `data/holidays/holidays_es_pt.parquet` | national holidays, Spain and Portugal | `fetch_holidays.py` |
| `data/omie/prices/omie_day_ahead_prices.parquet` | Iberian day-ahead price | `fetch_omie_prices.py` |

The regulated tariff values (tolls, charges, power terms) are typed into the script, each with its legal source.
They are the same values the Python code uses (`scripts/analysis/tou_tariff_schedule.py`,
`tou_industry_regulated_price.py`); the sources are in `docs/tou-policy-sources.md`.

## Which number comes from where

| Thesis number (`paper/numbers.tex`) | Value | Python script | R section |
|---|---|---|---|
| Replication, Wald range (`\ReplWaldLow`, `\ReplWaldHigh`) | −0.06 … −0.09 | `tou_lasso_paper.py`, `tou_evening_ddd.py` | 5A |
| Replication, Equation 4 column 4 (`\ReplColFour`) | −0.100 | `tou_elasticity_paper.py` | 5A |
| E0 elasticity, six summers (`\EzeroElas`) | −0.11 (−0.116) | `tou_industry_six_summer.py` | 5B |
| Large industry, regulated price (`\IndElasLow`, `\IndElasHigh`), 6.2 on E3 | −0.15 trend null, −0.32 mean null | `tou_six_two_e3.py` → `tou_tariff_drift.py` (pool) | 6A |
| Large industry, reduced form (`\IndReducedForm`) | −1.0 points per step | `tou_industry_regulated_price.py` (E6) | 6B |
| Medium firms 2021 (memory/notes; not a macro) | −0.175 points per step | `mf_period_calendar_estimate.py` | 6C |
| Medium firms, persistence 2022–25 (`\MFStep`, `\MFElas`) | −0.283, −0.025 | `firm_persistence.py` | 6D |
| Large industry, persistence 2022–25 (`\IndPersistStep`) | −0.136 | `firm_persistence.py` | 6D |

Not yet covered: households alone (GoiEner, `\HHElas`), the short-notice share (`\WindIVElas`, `\LambdaUpper*`),
the price effect of the load shift (`\PriceContrast`, chapter 9) and the descriptive price-setter shares.

## How close R and Python should be

Everything except the LASSO prediction step is deterministic and agrees to rounding: the cell designs (6B–6D) and the
tariff doses. The LASSO step chooses its penalty by 10-fold cross-validation, and the two languages draw the folds
with different random-number generators, so the estimates built on prediction errors (5A, 5B, 6A) agree within about
0.01 rather than to every digit. On the last run (4 December 2026) every gap was 0.003 or less except the 6A trend null:
R −0.139 (p 0.038) against Python −0.151 (p 0.027). A straight line through six placebo values, extended two years,
magnifies small differences in the placebos (R +0.240 … +0.085 against Python +0.238 … +0.094). The reduced form's
Python value (−1.00) is typed in at two decimals; R gives −0.995.

`scripts/analysis/tou_replication.R`, an earlier R check of section 5A alone, is kept for reference; `thesis_core.R`
contains the same computation.
