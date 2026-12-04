"""Policy what-ifs from the estimates already in hand (docs/specs/2026-12-03-policy-what-if-design.md).

    .venv/bin/python scripts/analysis/policy_what_if.py

A calibration, not a test: no parameter is re-estimated, and the scenario list is the one fixed in the design note.
Each scenario is a log shape tau_s(d, h) of low-voltage (E0) load against the no-reform load N (the registered
counterfactual of tou_price_effect.py), made energy-neutral by day, then re-cleared on the 2021 effective curves with
offers held fixed. Effect = price at the scenario load minus price at the no-reform load.

  W1  the 2.0TD period ladder scaled by k in {0, 0.5, 1, 1.5, 2}; map (a) nested CES (sigma_U, sigma_L), map (b) the
      E0 six-summer elasticity -0.116 (linear in the dose, anchored on the registered shift at k = 1)
  W2  the 2021 ladder with large industry's elasticity (-0.15 trend null, -0.32 mean null)
  W3  W1(b) at k = 1 plus hourly market-price exposure: lambda * eta * dln P_h, lambda in {0.01, 0.47, 0.71}
  W4  restated from the validity rerun (E0 only vs E0 + industry), not re-run

Checks K1 (the engine reproduces tou_price_effect.price_effect to EUR 0.01), K2 (CES share of the registered shift at
k = 1), K3 (extrapolation flags), K4 (MW moved rises with k). Writes outputs/tables/policy_what_if.csv.
"""
import sys
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tou_ces as C  # noqa: E402
import tou_ces_nested as NC  # noqa: E402
import tou_ddd as D  # noqa: E402
import tou_did as T  # noqa: E402
import tou_elasticity_paper as EL  # noqa: E402
import tou_evening_ddd as EV  # noqa: E402
import tou_price_effect as PE  # noqa: E402

OUT = T.OUT
NDRAW, SEED = 500, 20261203
ETA_E0, ETA_E0_SD = -0.116, 0.0369             # six-summer test (placebo sd), 2026-11-18-industry-six-summer-ri-design.md
ETA_IND = {"trend null": -0.15, "mean null": -0.32}
LAMBDAS = {"point 0.01": 0.01, "upper 0.47": 0.47, "upper 0.71": 0.71}
KS = [0.0, 0.5, 1.0, 1.5, 2.0]
SIG_SELECTED = (0.07251, 0.20125)               # "both (estimated)", tou_control_selection_candidates.csv
E21 = 100.81                                    # 2021 energy price of the industry spec and the design note's example
W4_E0, W4_BOTH = -2.391, -2.62036               # tou_price_effect_summary.csv; tou_validity_industrial.csv (main, neutral)


# ---------------------------------------------------------------- the engine
class Engine:
    """No-reform load N and the actual load A on a day x 24 grid; re-clearing of any scenario shape."""

    def __init__(self, x, cv, h, LT, b_reg):
        self.cv, self.h, self.LT = cv, h, LT
        days = LT.index
        xd = x[x.date.isin(days)]
        self.A = xd.pivot_table(index="date", columns="hour", values="load_es", aggfunc="sum").reindex(index=days, columns=range(24)).to_numpy()
        assert np.isfinite(self.A).all(), "missing E0 hours on a window day"
        self.kh = PE.type_of(np.arange(24))                                   # 0 peak, 1 mid, 2 off
        Breg = b_reg[self.kh][None, :]                                          # 1 x 24
        C0 = np.log((self.A * np.exp(-Breg)).sum(1) / self.A.sum(1))           # day constant, = PE's neutral C
        self.C0 = C0
        self.N = self.A * np.exp(-(Breg + C0[:, None]))                        # no-reform load, energy equal to A by day
        self.dj, self.hj = h.day.to_numpy(), h.hour.to_numpy()
        self.dt, self.hid = h.d_tot.to_numpy(), h.hid.to_numpy()
        assert np.allclose(self.A[self.dj, self.hj], h.load_es.to_numpy()), "grid and window hours disagree on E0 load"
        self.ev = np.isin(self.hj, PE.EVENING)
        self.ni = np.isin(self.hj, PE.NIGHT)
        self.p_N = self._prices(self.N[None, self.dj, self.hj])[0]

    def _prices(self, L):
        """Day-ahead price at E0 load L (draws x valid hours), buy side moved horizontally from the actual."""
        X = L - self.A[None, self.dj, self.hj]
        out = np.empty_like(X)
        for j in range(X.shape[1]):
            out[:, j] = self.cv.clear(self.hid[j], self.dt[j] + X[:, j])
        return out

    def load(self, tau):
        """Scenario load S = N exp(tau + c_d), c_d making each day's energy equal to N's. tau: draws x days x 24."""
        c = -np.log((self.N[None] * np.exp(tau)).sum(2) / self.N.sum(1)[None])
        return self.N[None] * np.exp(tau + c[:, :, None])

    def run(self, tau):
        S = self.load(tau)
        Sj = S[:, self.dj, self.hj]
        dp = self._prices(Sj) - self.p_N[None]
        Nj = self.N[self.dj, self.hj][None]
        return dict(
            mw_out_evening=(Nj - Sj)[:, self.ev].mean(1), mw_into_night=(Sj - Nj)[:, self.ni].mean(1),
            evening=dp[:, self.ev].mean(1), night=dp[:, self.ni].mean(1),
            contrast=dp[:, self.ev].mean(1) - dp[:, self.ni].mean(1),
            cost_meur=(dp * Sj).sum(1) / 1e6, cost_eur_mwh=(dp * Sj).sum(1) / Sj.sum(1),
            S_evening=Sj[:, self.ev].mean(1))

    def shape(self, per_type):
        """tau on the grid from a draws x 3 matrix of period-type log effects."""
        per_type = np.atleast_2d(per_type)
        return np.broadcast_to(per_type[:, self.kh][:, None, :], (per_type.shape[0], len(self.LT), 24)).copy()


# ---------------------------------------------------------------- the CES map
def ces_inputs():
    """Post-window CES arrays under the selected control, the refitted (sigma_U, sigma_L) and their covariance."""
    d, ebar = C.daily_frame()
    d = C.add_tastes(d)
    ld = pd.read_csv(OUT / "tou_control_selection_loadings.csv")
    lb = {r.ratio: [float(v) for v in r.loading.split(";")] for r in ld[ld.control == "both"].itertuples()}
    ctl = {"pt": (lb["P"][0], lb["M"][0]), "ptu": (lb["P"][1], lb["M"][1])}
    base = (d.pre | d.post) & d.both & d[[f"q_ptu_{k}" for k in C.K]].notna().all(axis=1)
    A = NC.add_eps(C.design(d, base, ctl), d)
    th, V, _, _ = NC.fit_n(A)
    post = d.loc[base, "post"].to_numpy()
    return dict(th=th, V=V, Y0=A["Y0"][post], dose=ladder_2021(), eps=A["eps"], ebar=ebar)


def ladder_2021():
    """The 2021 2.0TD ladder in the units the sigmas were estimated on (log all-in price change against the old flat
    2.0A toll and charge, EL.OLD), at the note's 2021 energy price E21: ln((T_k + E21) / (OLD + E21)), k = P, M, V.
    Review 2026-12-04: the instrument z (built at the pre-reform energy price, EUR 61.39) overstates this ladder ~1.5x."""
    t = pd.read_csv(OUT / "tou_tariff_prices_2021.csv")
    t = t[t.tariff == "2.0TD"].set_index("period").total_eur_mwh
    tot = np.array([t["P1"], t["P2"], t["P3"]])                  # P1 = peak, P2 = mid (flat), P3 = valley
    dose = np.log((tot + E21) / (EL.OLD + E21))
    assert abs((dose[0] - dose[2]) - np.log(233.93 / 106.81)) < 0.005, "2021 ladder does not match the design note's example"
    return dose


def ces_shape(theta, ci, k):
    """Mean over post-window days of ln w_type(k dose) - ln w_type(0): the shape the nested CES gives for ladder k."""
    rho = np.broadcast_to(ci["dose"], ci["Y0"].shape[:1] + (3,))
    w1 = NC.shares_nested(theta, ci["Y0"], k * rho, ci["eps"])
    w0 = NC.shares_nested(theta, ci["Y0"], 0.0 * rho, ci["eps"])
    return np.log(w1 / w0).mean(0)                  # P, M, V order = peak, mid, off


# ---------------------------------------------------------------- hourly exposure
def hourly_dlnp(eng):
    """ln( hourly all-in 2.0TD price / (day-mean energy price + the hour's toll and charge) ) on the day x 24 grid."""
    p, _ = EL.prices()
    p = p[p.date.isin(eng.LT.index)].copy()
    p["emean"] = p.groupby("date").energy.transform("mean")
    p["dl"] = np.log(p.price / (p.emean + p.charge))
    g = p.pivot_table(index="date", columns="hour", values="dl", aggfunc="mean").reindex(index=eng.LT.index, columns=range(24))
    miss = int(g.isna().to_numpy().sum())
    return np.nan_to_num(g.to_numpy()), miss


# ---------------------------------------------------------------- main
def summarise(lab, res, point, flag=""):
    row = dict(scenario=lab, extrapolation=flag)
    for key in ("mw_out_evening", "mw_into_night", "evening", "night", "contrast", "cost_meur", "cost_eur_mwh"):
        row[key] = float(point[key][0])
        if res is not None:
            row[f"{key}_p5"], row[f"{key}_p95"] = (float(np.percentile(res[key], q)) for q in (5, 95))
    return row


def main():
    x = D.prep(T.build("e0", end="2021-09-14"))
    errs = PE.get_errors(x)
    covid = x.date.between(*EV.COVID)
    pre = (x.date >= "2018-01-01") & (x.date <= "2020-12-31") & ~covid
    mask = pre | ((x.date >= PE.POST0) & (x.date <= PE.POST1))
    b_reg, _ = PE.effects(x, errs[("ES", "()")], errs[("PT", "()")], mask, PE.POST0, PE.POST1)
    print("registered period-type effects (peak, mid, off):", np.round(b_reg, 5), flush=True)
    cv = PE.Curves(PE.month_list("2021-06-01", "2021-09-30"))
    h, LT = PE.window_hours(x, cv, PE.POST0, PE.POST1)
    print(f"valid weekday hours {len(h)}, days {len(LT)}", flush=True)
    eng = Engine(x, cv, h, LT, b_reg)

    # K1: the engine against the registered function
    reg = PE.price_effect(cv, h, LT, b_reg[None, :], "neutral")
    reg_c = float(reg[:, eng.ev].mean() - reg[:, eng.ni].mean())
    k1 = eng.run(eng.shape(b_reg))
    gap = float(np.abs(k1["contrast"][0] - reg_c))
    print(f"K1 engine contrast {k1['contrast'][0]:+.4f} vs registered function {reg_c:+.4f} (file {W4_E0:+.3f}); |diff| {gap:.4f}", flush=True)
    assert gap <= 0.01, "K1 fails: the engine does not reproduce the registered price effect"
    assert abs(reg_c - W4_E0) <= 0.01, "K1 fails: the registered function no longer gives the registered -2.39 (data vintage)"

    rng = np.random.default_rng(SEED)
    eta_d = rng.normal(ETA_E0, ETA_E0_SD, NDRAW)
    rows = []

    # W1(b): the elasticity map, linear in the dose
    for k in KS:
        scale_d = (k * eta_d / ETA_E0)[:, None]
        res = eng.run(eng.shape(scale_d * b_reg[None, :]))
        pt = eng.run(eng.shape(k * b_reg[None, :]))
        rows.append(summarise(f"W1(b) ladder x{k:g}, elasticity map", res, pt, "extrapolation" if k > 1 else ""))
        print(f"W1(b) k={k:g}: out of evening {pt['mw_out_evening'][0]:.0f} MW, contrast {pt['contrast'][0]:+.2f}", flush=True)

    # W1(a): the nested CES map
    ci = ces_inputs()
    print(f"CES refit (selected control): sigma_U {ci['th'][0]:.5f}, sigma_L {ci['th'][1]:.5f} (registered {SIG_SELECTED})", flush=True)
    assert np.allclose(ci["th"], SIG_SELECTED, atol=2e-4), "CES refit does not reproduce the selected sigmas"
    th_d = rng.multivariate_normal(ci["th"], ci["V"], size=NDRAW)
    for k in KS:
        sh_d = np.array([ces_shape(t, ci, k) for t in th_d])
        res = eng.run(eng.shape(sh_d))
        pt = eng.run(eng.shape(ces_shape(ci["th"], ci, k)[None, :]))
        rows.append(summarise(f"W1(a) ladder x{k:g}, nested CES map", res, pt, "extrapolation" if k > 1 else ""))
        print(f"W1(a) k={k:g}: shape {np.round(ces_shape(ci['th'], ci, k), 4)}, out of evening {pt['mw_out_evening'][0]:.0f} MW, contrast {pt['contrast'][0]:+.2f}", flush=True)

    # K2: CES share of the registered shift at k = 1
    r_a = [r for r in rows if r["scenario"].startswith("W1(a) ladder x1,")][0]
    r_b = [r for r in rows if r["scenario"].startswith("W1(b) ladder x1,")][0]
    k2 = r_a["mw_out_evening"] / r_b["mw_out_evening"]
    print(f"K2 CES MW out of the evening / registered shift's, k = 1: {k2:.3f} (expected about 0.4)", flush=True)

    # W2: industry's elasticity on the 2021 ladder
    for lab, e in ETA_IND.items():
        pt = eng.run(eng.shape((e / ETA_E0) * b_reg[None, :]))
        rows.append(summarise(f"W2 low voltage at industry's {lab} elasticity ({e})", None, pt, "extrapolation" if e < -0.2 else ""))
        print(f"W2 {lab}: out of evening {pt['mw_out_evening'][0]:.0f} MW, contrast {pt['contrast'][0]:+.2f}", flush=True)

    # W3: hourly market-price exposure on top of the 2021 ladder
    dl, miss = hourly_dlnp(eng)
    print(f"W3 hourly log price deviation: {miss} missing grid hours set to 0; evening mean {dl[:, PE.EVENING].mean():+.4f}, night mean {dl[:, PE.NIGHT].mean():+.4f}", flush=True)
    base = eng.shape(b_reg[None, :])
    ladder_ev = float((eng.N[eng.dj, eng.hj] - eng.A[eng.dj, eng.hj])[eng.ev].mean())
    for lab, lam in LAMBDAS.items():
        res = eng.run(eng.shape((eta_d / ETA_E0)[:, None] * b_reg[None, :]) + lam * eta_d[:, None, None] * dl[None])
        pt = eng.run(base + lam * ETA_E0 * dl[None])
        row = summarise(f"W3 hourly exposure for all, lambda {lab}", res, pt)
        extra = (eng.A[eng.dj, eng.hj][eng.ev].mean() - pt["S_evening"][0])
        row["w3_extra_evening_share"] = extra / ladder_ev
        rows.append(row)
        print(f"W3 {lab}: extra evening MW {extra:.1f} = {100 * extra / ladder_ev:.1f}% of the ladder's {ladder_ev:.0f} MW; contrast {pt['contrast'][0]:+.2f}", flush=True)

    rows.append(dict(scenario="W4 E0 only (registered, restated)", contrast=W4_E0))
    rows.append(dict(scenario="W4 E0 + industry (validity rerun, restated)", contrast=W4_BOTH))
    rows.append(dict(scenario="W4 industry's share of the contrast (restated)", contrast=(W4_BOTH - W4_E0) / W4_BOTH))

    R = pd.DataFrame(rows)
    # K4: monotone in k for each map
    k4 = {}
    for m in ("W1(a)", "W1(b)"):
        v = R[R.scenario.str.startswith(m)].mw_out_evening.to_numpy()
        k4[m] = bool(np.all(np.diff(v) > 0))
    R["checks"] = ""
    R.loc[0, "checks"] = f"K1 diff {gap:.4f}; K2 {k2:.3f}; K4 {k4}"
    R.round(5).to_csv(OUT / "policy_what_if.csv", index=False)
    print(R.round(3).to_string(index=False), flush=True)
    print(f"\nK1 reproduction (<= EUR 0.01): pass ({gap:.4f})\nK2 CES share at k = 1: {k2:.3f}\nK3 extrapolation rows flagged: {int((R.extrapolation == 'extrapolation').sum())}\nK4 monotone: {k4}")
    assert all(k4.values()), "K4 fails: MW moved does not rise with k"


if __name__ == "__main__":
    main()
