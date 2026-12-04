#!/usr/bin/env python3
"""Policy what-if table for chapter 10, generated from outputs/tables/policy_what_if.csv (nothing typed by hand).

    .venv/bin/python scripts/build/paper_policy_table.py

Design: docs/specs/2026-12-03-policy-what-if-design.md. Writes paper/tables/policy_what_if.tex.
"""
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parent.parent.parent
R = pd.read_csv(ROOT / "outputs" / "tables" / "policy_what_if.csv").set_index("scenario")
OUT = ROOT / "paper" / "tables" / "policy_what_if.tex"

num = lambda v, d: f"${v:.{d}f}$".replace("-", "-")
band = lambda r, k, d: "" if pd.isna(r.get(f"{k}_p5")) else f" \\scriptsize[{r[f'{k}_p5']:.{d}f}, {r[f'{k}_p95']:.{d}f}]"


def row(label, key, star=False):
    r = R.loc[key]
    cells = [f"{r.mw_out_evening:.0f}{band(r, 'mw_out_evening', 0)}",
             f"{r.contrast:.2f}{band(r, 'contrast', 2)}",
             f"{r.cost_eur_mwh:+.3f}"]
    return f"{label}{'$^{*}$' if star else ''} & " + " & ".join(cells) + r" \\"


def main():
    L = [r"\begin{table}[t]", r"\centering\small",
         r"\caption{What other tariff designs would have done, summer 2021 (weekdays, 1 June--14 September). "
         r"MW: mean low-voltage load moved out of 18--21h against no reform. Contrast: evening minus night day-ahead "
         r"price change, \euro/MWh, offers held fixed. Cost: change in low-voltage wholesale cost, \euro/MWh. "
         r"5th--95th percentiles in brackets. $^{*}$ outside the doses seen in 2021.}",
         r"\label{tab:policy-what-if}",
         r"\begin{tabular}{lrrr}", r"\toprule",
         r"Scenario & MW out of evening & Price contrast & Cost \\", r"\midrule",
         r"\multicolumn{4}{l}{\emph{Period ladder scaled by $k$; elasticity map ($\eta=-0.116$)}} \\"]
    for k, s in (("0.5", False), ("1", False), ("1.5", True), ("2", True)):
        L.append(row(f"\\quad $k={k}$", f"W1(b) ladder x{k}, elasticity map", s))
    L.append(r"\multicolumn{4}{l}{\emph{Period ladder scaled by $k$; nested CES map ($\sigma_U=0.073$, $\sigma_L=0.201$)}} \\")
    for k, s in (("0.5", False), ("1", False), ("1.5", True), ("2", True)):
        L.append(row(f"\\quad $k={k}$", f"W1(a) ladder x{k}, nested CES map", s))
    L.append(r"\multicolumn{4}{l}{\emph{Low voltage as responsive as large industry (2021 ladder)}} \\")
    L.append(row(r"\quad $\eta=-0.15$", "W2 low voltage at industry's trend null elasticity (-0.15)"))
    L.append(row(r"\quad $\eta=-0.32$", "W2 low voltage at industry's mean null elasticity (-0.32)", True))
    L.append(r"\multicolumn{4}{l}{\emph{2021 ladder plus hourly market-price exposure for all}} \\")
    for lab, key in ((r"\quad $\lambda=0.01$ (point)", "W3 hourly exposure for all, lambda point 0.01"),
                     (r"\quad $\lambda=0.47$ (upper bound)", "W3 hourly exposure for all, lambda upper 0.47"),
                     (r"\quad $\lambda=0.71$ (upper bound)", "W3 hourly exposure for all, lambda upper 0.71")):
        L.append(row(lab, key))
    L += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    OUT.write_text("\n".join(L) + "\n")
    print(f"wrote {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
