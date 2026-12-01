"""Figures: the demand response to the 1 June 2021 reform, before and after (descriptive; no estimation).

1. paper/figures/reform_lowvoltage_by_month.pdf (.png): low voltage (E0, ESIOS 1201), evening (18-21h) minus night
   (0-7h) LASSO prediction error, Spain minus Portugal (REN), in % points, by month January-September. 2021 against the
   range of the six normal years 2014-2019; working days and weekends (off-peak all day under the new tariff) side by
   side. Errors are the cached leave-one-year-out errors of the six-summer test
   (data/cache_tou/six_summer_errors_e3.parquet, built by tou_industry_six_summer / the 6.2-on-E3 rerun): normal year Y
   uses the model that leaves Y out, 2021 the model on all clean years 2014-2020. 2021 stops at 15 September.
2. paper/figures/reform_industry_by_hour.pdf (.png): large industry (6.2 on E3 = ESIOS 1204, 6.3 = 1217, 6.4 = 1218),
   working days, July and August: each hour's share of daily load (100 x load / daily mean) in 2021 minus its mean over
   the normal summers 2014-2019, averaged over the three tariffs; bars coloured by the reform's change in the hour's
   period (old - new period; > 0 = dearer). Grey band: range of the same statistic for each normal summer against the
   other five. Same cells as the registered E6 reduced form (tou_industry_regulated_price.py); pooled over June-September
   the slope on the period change is printed as a check (registered -1.0 on series 1216; about -1.05 on E3).

    .venv/bin/python scripts/analysis/fig_reform_response.py
"""
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fig_style as S  # noqa: E402
import tou_cross_tariff as CT  # noqa: E402
import tou_industry_six_summer as S6  # noqa: E402
import tou_tariff_schedule as TS  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent.parent
FIG = ROOT / "paper" / "figures"
ERRORS = CT.CACHE / "six_summer_errors_e3.parquet"
MON = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep"]
LOW = "#d4581f"                                      # low-voltage series colour (supervisor page)
DEARER, CHEAPER, SAME = "#c8412f", "#6250d6", "#8d989e"
BAND = "#e4e6e7"


def lowvoltage_by_month():
    x = S6.build()
    c = pd.read_parquet(ERRORS)
    assert len(x) == len(c), "error cache does not match the build frame"
    ev, ni = x.hour.isin([18, 19, 20, 21]).to_numpy(), (x.hour < 8).to_numpy()

    def stat(key, yr, kind):
        e = (c[f"E0|{key}"] - c[f"PT|{key}"]).to_numpy()
        m = (x.date.dt.year == yr).to_numpy() & (x.kind == kind).to_numpy() & (x.date.dt.month <= 9).to_numpy()
        if yr == 2021:
            m &= (x.date <= S6.R1).to_numpy()
        d = pd.DataFrame({"mo": x.date.dt.month[m].to_numpy(), "ev": np.where(ev[m], e[m], np.nan),
                          "ni": np.where(ni[m], e[m], np.nan)})
        g = d.groupby("mo")
        return (g.ev.mean() - g.ni.mean()) * 100

    out = {}
    for kind in ("work", "wknd"):
        pl = pd.concat({y: stat(f"({y},)", y, kind) for y in S6.SUMMERS}, axis=1)
        out[kind] = pd.DataFrame({"y2021": stat("()", 2021, kind), "lo": pl.min(axis=1), "hi": pl.max(axis=1),
                                  "mean": pl.mean(axis=1)})
    S.apply()
    fig, axes = plt.subplots(1, 2, figsize=(6.3, 2.6), sharey=True, gridspec_kw={"wspace": 0.08})
    for ax, (kind, title) in zip(axes, (("work", "Working days (peak and off-peak prices)"),
                                        ("wknd", "Weekends (off-peak all day)"))):
        d = out[kind]
        xs = np.arange(len(d))
        ax.bar(xs, d.hi - d.lo, bottom=d.lo, width=0.72, color=BAND, label="range of six normal years (2014–2019)")
        ax.bar(xs, d.y2021, width=0.4, color=LOW, label="2021")
        ax.axhline(0, color=S.INK3, lw=0.6)
        ax.axvline(4.5, color=S.INK, lw=0.8, ls="--")
        ax.text(4.6, 15, "reform 1 June", fontsize=7, color=S.INK, va="top")
        ax.set_xticks(xs)
        ax.set_xticklabels(MON)
        ax.set_title(title, loc="left", color=S.INK, fontweight="bold")
        S.clean_axes(ax)
    axes[0].set_ylabel("evening − night, % points")
    h, lab = axes[0].get_legend_handles_labels()
    fig.legend(h, lab, loc="lower center", ncol=2, fontsize=6.5, bbox_to_anchor=(0.5, -0.06))
    FIG.mkdir(parents=True, exist_ok=True)
    fig.savefig(FIG / "reform_lowvoltage_by_month.pdf")
    fig.savefig(FIG / "reform_lowvoltage_by_month.png", dpi=170)
    plt.close(fig)
    for k, d in out.items():
        print(k)
        print(d.round(2).to_string())


def industry_by_hour():
    hol = TS.holidays()
    sched = TS.schedule(pd.date_range("2021-06-01", "2021-09-30"))
    rk = sched[(sched.date.dt.dayofweek < 5) & ~sched.date.isin(hol)].assign(
        m=lambda d: d.date.dt.month, d_rank=lambda d: d.old_period - d.new_period)
    rk = rk.groupby(["tariff", "m", "hour"]).d_rank.mean()
    cells = []
    for n, ids in {"6.2": [1204], "6.3": [1217], "6.4": [1218]}.items():
        d = CT.esios_load(ids)
        d = d[(d.date.dt.dayofweek < 5) & ~d.date.isin(hol) & d.date.dt.month.between(6, 9)]
        d = d.assign(s=100 * d.v / d.groupby("date").v.transform("mean"), y=d.date.dt.year, m=d.date.dt.month)
        g = d.groupby(["y", "m", "hour"]).s.mean().unstack("y")
        g["d_rank"] = [rk.get((n, m, h), np.nan) for m, h in g.index]
        cells.append(g)
    C = pd.concat(cells)
    yrs = [y for y in S6.SUMMERS if y in C.columns]
    C["dev"] = C[2021] - C[yrs].mean(axis=1)
    X = np.c_[np.ones(len(C)), C.d_rank]
    print(f"check: pooled slope June-September {np.linalg.lstsq(X, C.dev.to_numpy(), rcond=None)[0][1]:+.3f} "
          "points per period step (registered -1.0 on series 1216)")
    S.apply()
    fig, axes = plt.subplots(1, 2, figsize=(6.3, 2.6), sharey=True, gridspec_kw={"wspace": 0.08})
    for ax, (m, title) in zip(axes, ((7, "July: 9–10h and 19–21h one period dearer"),
                                     (8, "August: daytime two to three periods dearer"))):
        sub = C.xs(m, level="m")
        dev = sub.groupby(level="hour").dev.mean()
        dr = sub.groupby(level="hour").d_rank.mean()
        pl = pd.concat({y: (sub[y] - sub[[o for o in yrs if o != y]].mean(axis=1)).groupby(level="hour").mean()
                        for y in yrs}, axis=1)
        hs = np.arange(24)
        ax.bar(hs, pl.max(axis=1) - pl.min(axis=1), bottom=pl.min(axis=1), width=0.9, color=BAND)
        cols = [DEARER if r > 0 else CHEAPER if r < 0 else SAME for r in dr]
        ax.bar(hs, dev, width=0.6, color=cols)
        ax.axhline(0, color=S.INK3, lw=0.6)
        ax.set_xticks(range(0, 24, 3))
        ax.set_xticklabels([f"{h}h" for h in range(0, 24, 3)])
        ax.set_title(title, loc="left", color=S.INK, fontweight="bold")
        S.clean_axes(ax)
        print(f"month {m}: change by hour {dev.round(2).tolist()}; period change {dr.round(1).tolist()}")
    axes[0].set_ylabel("change in hour's share, points")
    handles = [plt.Rectangle((0, 0), 1, 1, color=c) for c in (DEARER, CHEAPER, SAME, BAND)]
    fig.legend(handles, ["hour became dearer", "hour became cheaper", "unchanged", "range of normal summers"],
               loc="lower center", ncol=4, fontsize=6.5, bbox_to_anchor=(0.5, -0.06))
    fig.savefig(FIG / "reform_industry_by_hour.pdf")
    fig.savefig(FIG / "reform_industry_by_hour.png", dpi=170)
    plt.close(fig)


def main():
    lowvoltage_by_month()
    industry_by_hour()


if __name__ == "__main__":
    main()
