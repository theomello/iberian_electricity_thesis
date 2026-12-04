#!/usr/bin/env Rscript
# =====================================================================================================================
# thesis_core.R: the thesis's headline estimates, rebuilt in R from the parsed data
# =====================================================================================================================
#
# WHAT THIS IS
#   A second, independent implementation of the numbers the thesis stands on (paper/numbers.tex, chapters 6 and 7).
#   The main pipeline is in Python (scripts/analysis/). This file redoes the same steps in R, starting from the same
#   parsed input files, so that
#     (a) a reader can check every headline number without Python, and
#     (b) a coding error in either language shows up as a disagreement between the two.
#   It covers the data work (building the hourly panel, clocks, holidays, tariff calendars) and the estimation. It does
#   NOT download anything: the Python fetchers (scripts/fetch/) produce the input files; see README.md beside this file.
#
# HOW TO RUN
#   Rscript scripts/replication/thesis_core.R              # from anywhere inside the repository
#   or, in RStudio:  source("scripts/replication/thesis_core.R")
#   Runtime: about 6 minutes on a 4-core laptop; nearly all of it is the prediction step (section 3).
#
# WHAT IT WRITES
#   outputs/tables/thesis_core_R.csv : one row per headline number, with the R value, the Python value and the gap.
#   The same table is printed at the end.
#
# HOW CLOSE R AND PYTHON SHOULD BE
#   Every step except one is deterministic and agrees to rounding. The exception is the LASSO prediction step
#   (section 3): it chooses its penalty by 10-fold cross-validation, and R and Python split the days into folds with
#   different random-number generators. The chosen penalty, and so the prediction errors, differ slightly. Expect
#   the estimates that rest on those errors (sections 5 and 6A) to agree within about 0.01; the largest gap is the
#   large-industry trend null (R -0.139 against Python -0.151), whose placebo line is sensitive to small shifts. The cell
#   estimates of sections 6B-6D use no prediction step and agree to rounding.
#
# CONTENTS
#   0  Setup
#   1  Data: demand, temperature, holidays and prices -> one hourly panel, Spain and Portugal side by side
#   2  Regulated tariffs: the price period of every hour before and after 1 June 2021, and the price change
#   3  The prediction step: what demand would have been without the reform (LASSO)
#   4  Estimators used by several chapters: the fixed-effects regression and the placebo-summer tests
#   5  Chapter 6: households and small consumers (E0)
#   6  Chapter 7: firms (large industry, medium firms, persistence 2022-2025)
#   7  R beside Python
#
# TERMS USED THROUGHOUT
#   The reform     On 1 June 2021 Spain replaced its regulated network tariffs. Every consumer moved to a calendar of
#                  price periods: dear hours (P1), cheap hours (P6) and steps in between, set by hour, day type and
#                  season. For many hours the period changed, so the regulated part of the price rose or fell. That
#                  change, fixed by the regulator and not by the market, is what the thesis uses to measure how
#                  demand responds to price.
#   Elasticity     The % change in electricity used when its price rises by 1%. An elasticity of -0.1 means a 10%
#                  dearer hour sees about 1% less use.
#   ESIOS          The data portal of Red Electrica (REE), Spain's grid operator. Demand by consumer group:
#                  E0 = low voltage (households and small businesses, indicator 1201); E1-E6 = higher voltage
#                  levels (1202-1207); 6.2, 6.3, 6.4 = the large-industry tariffs (1216-1218).
#   REN            Redes Energeticas Nacionais, Portugal's grid operator. Portuguese demand is the comparison series:
#                  Portugal shares Spain's wholesale market and has a similar climate, but did not have the reform.
#   OMIE           The Iberian day-ahead electricity market; its Spanish price is the wholesale energy cost.
#   Tariff 6.1TD   Medium firms (1-30 kV); 6.2TD, 6.3TD, 6.4TD: large industry at 30-72.5 kV, 72.5-145 kV and above.
#   Placebo summer A pre-reform summer (2014-2019) put through exactly the same steps as 2021, as if the reform had
#                  happened then. The spread of the placebo estimates is the "no-reform" noise that the 2021 estimate
#                  is judged against.
# =====================================================================================================================


# =====================================================================================================================
# 0  SETUP
# =====================================================================================================================
suppressPackageStartupMessages({
  library(arrow)       # reads the parquet files written by the Python fetchers
  library(data.table)  # fast tables
  library(glmnet)      # LASSO
  library(fixest)      # regressions with many fixed effects, clustered standard errors
  library(parallel)    # runs the prediction models side by side
})
options(width = 200)
setFixest_notes(FALSE)

find_root <- function() {   # the repository root: the first folder upwards that holds both data/ and scripts/
  f <- sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE))
  for (d in c(if (length(f)) dirname(normalizePath(f)), getwd())) {   # the script's own folder, then the working folder
    while (dirname(d) != d) {
      if (dir.exists(file.path(d, "data")) && dir.exists(file.path(d, "scripts"))) return(d)
      d <- dirname(d)
    }
  }
  stop("Run this from inside the repository.")
}
ROOT  <- find_root()
CORES <- if (.Platform$OS.type == "unix") max(1L, min(4L, detectCores() - 1L)) else 1L  # forking is not available on Windows
rd    <- function(p, ...) as.data.table(read_parquet(file.path(ROOT, p), ...))
D     <- as.Date
say   <- function(...) cat(sprintf(...), "\n", sep = "")

REFORM  <- D("2021-06-01")                     # the reform starts
WIN_END <- D("2021-09-15")                     # the treated window: 1 June - 15 September 2021 (107 days)
COVID   <- D(c("2020-03-01", "2020-06-30"))    # lockdown months: left out everywhere, demand was not normal
in_covid <- function(d) d >= COVID[1] & d <= COVID[2]
SUMMERS <- 2014:2019                           # placebo summers
t0 <- Sys.time()


# =====================================================================================================================
# 1  DATA
# ---------------------------------------------------------------------------------------------------------------------
# Every source stamps its hours in UTC (universal time). A consumer, however, lives on local time: a household that
# shifts its washing machine to 23h reacts to the Madrid clock, not the UTC one. So each series is converted to its own
# local clock (Spain: Madrid, Portugal: Lisbon, one hour behind) and the two countries are lined up on the same local
# date and hour. On the autumn clock change one local hour occurs twice (hour 2 in Madrid, hour 1 in Lisbon); the first
# one is kept, as in Python.
# =====================================================================================================================
local_clock <- function(utc, tz) { lt <- as.POSIXlt(utc, tz = tz); list(date = as.Date(lt), hour = lt$hour) }
dow0 <- function(d) (as.POSIXlt(d)$wday + 6L) %% 7L   # day of week, Monday = 0 ... Sunday = 6

# Holidays. Spain: the national holidays (marked "national" in the table, read from the Andalusian row, AN, which
# carries the national list). Portugal: its national holidays.
hol <- rd("data/holidays/holidays_es_pt.parquet")
HOL_ES <- unique(as.Date(hol[area == "AN" & mark == "national", date], tz = "UTC"))
HOL_PT <- unique(as.Date(hol[area == "PT", date], tz = "UTC"))

# Spanish demand from ESIOS, by UTC hour. Several indicators can be summed (e.g. E1 + E2). One quirk of the source:
# E5 (indicator 1206) has no row at all in hours when it is zero, so a missing E5 hour counts as zero; a missing hour in
# any other component leaves the sum missing.
esios_utc <- function(ids) {
  parts <- lapply(ids, function(i) {
    d <- rd(sprintf("data/esios/esios_%d.parquet", i), col_select = c("utc_timestamp", "value"))
    d <- d[!duplicated(utc_timestamp)]
    setnames(d, c("utc", paste0("v", i)))
  })
  d <- Reduce(function(a, b) merge(a, b, by = "utc", all = TRUE), parts)
  rest <- paste0("v", setdiff(ids, 1206))
  if (length(rest)) d <- d[complete.cases(d[, ..rest])]
  if (1206 %in% ids) d[is.na(v1206), v1206 := 0]
  d[, .(utc, load = rowSums(.SD)), .SDcols = paste0("v", ids)][order(utc)]
}
esios_load <- function(ids) {   # the same, on the Madrid clock
  d <- esios_utc(ids)
  lc <- local_clock(d$utc, "Europe/Madrid")
  out <- data.table(date = lc$date, hour = lc$hour, v = d$load)
  out[!duplicated(out[, .(date, hour)])]
}

# Portuguese demand from REN: 15-minute values, averaged to the hour.
PT_LOAD <- local({
  p <- rd("data/ren/ren_production_15min.parquet", col_select = c("series", "utc_timestamp", "value_mw"))
  p <- p[series == "Consumption"][!duplicated(utc_timestamp)]
  p[, utc := utc_timestamp - as.numeric(utc_timestamp) %% 3600]
  p[, .(load = mean(value_mw, na.rm = TRUE)), by = utc][order(utc)]
})

# Temperature: hourly 2-metre temperature in each country's large cities, averaged across the cities.
TEMP <- local({
  t <- rd("data/weather/temperature_population_hourly.parquet", col_select = c("country", "utc_timestamp", "temperature_2m"))
  list(ES = t[country == "ES", .(temp = mean(temperature_2m, na.rm = TRUE)), by = .(utc = utc_timestamp)],
       PT = t[country == "PT", .(temp = mean(temperature_2m, na.rm = TRUE)), by = .(utc = utc_timestamp)])
})

# Wholesale price: OMIE day-ahead, Spanish zone, hourly products only (the market went to 15 minutes in October 2025,
# after every window used here).
OMIE <- local({
  o <- rd("data/omie/prices/omie_day_ahead_prices.parquet", col_select = c("utc_timestamp", "price_es", "resolution_min"))
  o <- o[resolution_min == 60][order(utc_timestamp)]
  lc <- local_clock(o$utc_timestamp, "Europe/Madrid")
  o <- data.table(date = lc$date, hour = lc$hour, p = o$price_es)
  o[!duplicated(o[, .(date, hour)])]
})
# E: the mean wholesale price over the treated window. The regulated part of the price is added to this energy cost to
# get the full price a consumer faces; using one fixed E keeps the dose a pure product of the regulator's choices.
E_BAR <- OMIE[date >= REFORM & date <= WIN_END, mean(p)]

# One country on its local clock: hours with both demand and temperature, from `start` (UTC) to `last` (local date).
country_frame <- function(load, temp, tz, start, last) {
  d <- merge(load, temp, by = "utc")[!is.na(load) & !is.na(temp)]
  d <- d[utc >= as.POSIXct(start, tz = "UTC") & utc < as.POSIXct(last + 2, tz = "UTC")][order(utc)]
  lc <- local_clock(d$utc, tz)
  d[, `:=`(date = lc$date, hour = lc$hour)]
  d[!duplicated(d[, .(date, hour)]), .(date, hour, load, temp)]
}

# THE PANEL: one row per local date and hour, Spanish demand (the indicators `es_ids`) beside Portuguese demand,
# both countries' temperatures and holidays. Only hours present in both countries are kept.
build_panel <- function(es_ids, start, last) {
  ES <- country_frame(esios_utc(es_ids), TEMP$ES, "Europe/Madrid", start, last)
  PT <- country_frame(PT_LOAD, TEMP$PT, "Europe/Lisbon", start, last)
  x <- merge(ES, PT, by = c("date", "hour"), suffixes = c("_es", "_pt"))
  x <- x[complete.cases(x) & date <= last][order(date, hour)]
  x[, `:=`(dow = dow0(date), month = month(date), year = year(date),
           hol_es = as.integer(date %in% HOL_ES), hol_pt = as.integer(date %in% HOL_PT))]
  x[, weekend := dow >= 5 | hol_es == 1]   # Spanish weekends and national holidays: all-day cheap period after the reform
  x[, rid := .I]                           # row id, used to look up each row's price change
  x[]
}
say("[1] data read (%.0f s); mean OMIE price, 1 Jun - 15 Sep 2021: %.2f EUR/MWh", as.numeric(Sys.time() - t0, units = "secs"), E_BAR)


# =====================================================================================================================
# 2  REGULATED TARIFFS
# ---------------------------------------------------------------------------------------------------------------------
# For every date and hour: its price period under the old tariffs (to 31 May 2021) and under the new ones (from 1 June
# 2021), and the regulated price of that period. The "dose" of an hour is the change in the log of the full price:
#
#     dose = ln[(E + new regulated price) / (E + old regulated price)]
#
# Worked example, tariff 6.2 on Wednesday 14 July 2021 at 19h: old period 2, new period 1. The regulated part (energy
# term plus power term per MWh) goes from 24.18 to 52.50 EUR/MWh. With E = 100.81 EUR/MWh the full price goes from
# 125.0 to 153.3, so the dose is ln(153.3 / 125.0) = +0.20 (about 23% dearer). At 3h the same day both regimes put
# the hour in the cheapest period and the dose is -0.003, practically zero. The reform thus made some hours dearer
# and left others alone, on a calendar fixed in advance: a clean source of price variation.
#
# Sources: energy terms in docs/tou-policy-sources.md (read from the BOE); power terms as in
# scripts/analysis/tou_industry_regulated_price.py (read twice, XML and PDF).
# =====================================================================================================================
# New regime: tolls + charges, EUR/MWh, periods P1..P6 (2.0TD: P1..P3). Tolls: CNMC resolution BOE-A-2021-4565 annex I
# 1.b; charges: Orden TED/371/2021. (Circular CNMC 3/2020 sets the method and the period calendar.)
NEW_PRICE <- list("2.0" = c(133.118, 41.772, 6.001),
                  "3.0" = c(77.436, 59.310, 32.102, 17.413, 7.897, 5.056),
                  "6.1" = c(50.891, 39.222, 21.931, 12.193, 4.437, 2.892),
                  "6.2" = c(25.404, 19.571, 10.941, 6.151, 2.108, 1.383),
                  "6.3" = c(21.974, 17.208, 9.868, 4.756, 1.845, 1.250),
                  "6.4" = c(13.458, 10.452, 5.904, 3.933, 0.775, 0.550))
# Old regime: access-toll energy terms, EUR/MWh. Orden IET/107/2014 and IET/2444/2014. 2.0A was one flat price.
OLD_PRICE <- list("2.0" = 44.027,
                  "3.0" = c(18.762, 12.575, 4.670),
                  "6.1" = c(26.674, 19.921, 10.615, 5.283, 3.411, 2.137),
                  "6.2" = c(15.587, 11.641, 6.204, 3.087, 1.993, 1.247),
                  "6.3" = c(15.048, 11.237, 5.987, 2.979, 1.924, 1.206),
                  "6.4" = c(8.465, 7.022, 4.025, 2.285, 1.475, 1.018))
# Power terms (EUR per kW of contracted capacity per year), by period. Treated as an extra per-period price by spreading
# them over the period's hours (an assumption of the design: exact only if the hour sets the period's peak).
# Old: Orden IET/107/2014 annex I (6.1A: IET/2444/2014). New: network part, CNMC BOE-A-2021-4565 annex I 1.a, plus charges, Orden TED/371/2021.
PW_OLD <- list("6.1" = c(39.139427, 19.586654, 14.334178, 14.334178, 14.334178, 6.540177),
               "6.2" = c(22.158348, 11.088763, 8.115134, 8.115134, 8.115134, 3.702649),
               "6.3" = c(18.916198, 9.466286, 6.927750, 6.927750, 6.927750, 3.160887),
               "6.4" = c(13.706285, 6.859077, 5.019707, 5.019707, 5.019707, 2.290315))
PW_NEW <- list("6.1" = c(21.245192, 21.245192, 11.530748, 8.716048, 0.560259, 0.560259) + c(9.290603, 4.649513, 3.378401, 3.378401, 3.378401, 1.548434),
               "6.2" = c(15.272489, 15.272489, 7.484607, 6.676931, 0.459003, 0.459003) + c(5.455758, 2.730784, 1.983912, 1.983912, 1.983912, 0.909293),
               "6.3" = c(11.548232, 11.548232, 6.320362, 3.694683, 0.708338, 0.708338) + c(4.368324, 2.186024, 1.588236, 1.588236, 1.588236, 0.728054),
               "6.4" = c(12.051156, 9.236539, 4.442575, 3.369751, 0.628452, 0.628452) + c(2.136839, 1.069310, 0.777032, 0.777032, 0.777032, 0.356140))

# The calendars: which period each hour belongs to.
calendar <- function(dates) {
  cl <- CJ(date = sort(unique(dates)), hour = 0:23)
  cl[, `:=`(m = month(date), md = mday(date), dw = dow0(date), h = date %in% HOL_ES)]
  off_new <- cl[, dw >= 5 | h | (m == 1 & md == 6) | hour < 8]   # new regime: weekends, holidays, 6 January, 0-8h
  # NEW six periods (3.0TD and 6.xTD; Circular 3/2020 art. 7). Months fall in four seasons; the season sets the
  # dearest period the hour can reach; 9-14h and 18-22h are that period, other working hours one step cheaper.
  cl[, base := fcase(m %in% c(1, 2, 7, 12), 1L, m %in% c(3, 11), 2L, m %in% c(6, 8, 9), 3L, default = 4L)]
  cl[, new6 := fifelse(off_new, 6L, fifelse((hour >= 9 & hour < 14) | (hour >= 18 & hour < 22), base, base + 1L))]
  # NEW three periods for 2.0TD (households): peak 10-14h and 18-22h, valley nights and non-working days, flat between.
  cl[, new3 := fifelse(off_new, 3L, fifelse((hour >= 10 & hour < 14) | (hour >= 18 & hour < 22), 1L, 2L))]
  # OLD six periods (6.1A-6.4; Orden ITC/2794/2007 annex II). Day types: A Dec-Feb, A1 late June and July, B early June
  # and September, B1 March and November, C April, May, October, D weekends, national holidays and all of August.
  cl[, dtype := fcase(dw >= 5 | h | m == 8, "D", m %in% c(12, 1, 2), "A", m == 7 | (m == 6 & md > 15), "A1",
                      m == 9 | (m == 6 & md <= 15), "B", m %in% c(3, 11), "B1", default = "C")]
  cl[, old6 := fcase(dtype == "D" | hour < 8, 6L,
                     dtype == "A",  fifelse((hour >= 10 & hour < 13) | (hour >= 18 & hour < 21), 1L, 2L),
                     dtype == "A1", fifelse(hour >= 11 & hour < 19, 1L, 2L),
                     dtype == "B",  fifelse(hour >= 9 & hour < 15, 3L, 4L),
                     dtype == "B1", fifelse(hour >= 16 & hour < 22, 3L, 4L),
                     default = 5L)]
  # OLD three periods for 3.0A (small business): every day alike; peak 11-15h in summer time, 18-22h in winter time.
  summer <- unique(cl[, .(date)])[, s := as.POSIXlt(as.POSIXct(paste(date, "12:00"), tz = "Europe/Madrid"))$isdst == 1]
  cl[summer, on = "date", summer := i.s]
  cl[, old3 := fifelse(hour < 8, 3L, fifelse(fifelse(summer, hour >= 11 & hour < 15, hour >= 18 & hour < 22), 1L, 2L))]
  cl[, .(date, hour, new6, new3, old6, old3)]
}

# Power term per MWh: the yearly EUR/kW of a period spread over the hours that period has in a year (2019 calendar).
CAL19 <- calendar(seq(D("2019-01-01"), D("2019-12-31"), by = "day"))
H_OLD <- tabulate(CAL19$old6, 6); H_NEW <- tabulate(CAL19$new6, 6)
W_OLD <- lapply(PW_OLD, function(v) 1000 * v / H_OLD)
W_NEW <- lapply(PW_NEW, function(v) 1000 * v / H_NEW)

# Dose for firms on tariff `tar` (6.1-6.4): energy term plus power term, old against new.
dose_firm <- function(cl, tar, E) {
  log((E + NEW_PRICE[[tar]][cl$new6] + W_NEW[[tar]][cl$new6]) / (E + OLD_PRICE[[tar]][cl$old6] + W_OLD[[tar]][cl$old6]))
}
# Dose for low-voltage demand (E0): energy terms only, as registered in the Python cross-tariff design (power terms left
# out), as a mix of the two tariffs in E0: 69% 2.0A -> 2.0TD (up to 15 kW, mostly households) and 31% 3.0A -> 3.0TD
# (above 15 kW), energy shares measured in 2024-26 (design amendment of 2026-11-12).
dose_E0 <- function(cl, E) {
  0.69 * log((E + NEW_PRICE[["2.0"]][cl$new3]) / (E + OLD_PRICE[["2.0"]])) +
  0.31 * log((E + NEW_PRICE[["3.0"]][cl$new6]) / (E + OLD_PRICE[["3.0"]][cl$old3]))
}
say("[2] tariff calendars ready; hours per new period in 2019: %s", paste(H_NEW, collapse = " "))


# =====================================================================================================================
# 3  THE PREDICTION STEP (LASSO)
# ---------------------------------------------------------------------------------------------------------------------
# To see a response to the reform, we need what demand WOULD have been without it. The method follows Enrich, Li,
# Mizrahi and Reguant (2024), who studied the same reform for households, and Burlig et al. (2020):
#   - For each country and each hour of the day (24 separate models), learn how log demand depends on calendar and
#     weather on pre-reform days up to 31 December 2020 (lockdown months out): month, weekend, holiday, that hour's temperature, the day's minimum and
#     maximum temperature, and all their squares and pairwise products.
#   - LASSO (least absolute shrinkage and selection operator) is a regression that sets the coefficients of unhelpful
#     terms to zero, so the many products do not overfit. How hard it shrinks is chosen by 10-fold cross-validation:
#     the days are split into 10 groups, each predicted from the other nine; we take the strongest shrinkage whose
#     error is within one standard error of the best (the "one-standard-error rule").
#   - The prediction error (actual minus predicted log demand) of every hour is the outcome of the next step. Weather
#     and the calendar are already taken out; what remains in 2021 includes the response to the reform.
# The comparison country (Portugal) goes through the same step, so that anything common to Iberia (the 2021 price
# spike, a heat wave) shows up in both errors and drops out when they are compared.
#
# For the placebo summers (section 4) the model that predicts summer Y is trained WITHOUT year Y ("leave one year
# out"), so a placebo summer is predicted out of sample exactly as 2021 is.
# =====================================================================================================================
poly2 <- function(B) {   # B, plus every square and pairwise product of its columns; exact duplicates dropped
  p <- ncol(B); ij <- which(upper.tri(diag(p), diag = TRUE), arr.ind = TRUE)
  P <- cbind(B, B[, ij[, 1], drop = FALSE] * B[, ij[, 2], drop = FALSE])
  P[, !duplicated(t(round(P, 10))), drop = FALSE]
}
lasso_errors <- function(x, load, temp, hol, exclude = integer(0), train_end = D("2020-12-31")) {
  use <- which(!is.na(x[[load]]))
  d <- data.table(date = x$date[use], hour = x$hour[use], month = x$month[use], dow = x$dow[use], year = x$year[use],
                  y = log(x[[load]][use]), t = x[[temp]][use], hol = x[[hol]][use])
  d[, `:=`(tmin = min(t), tmax = max(t)), by = date]
  err <- rep(NA_real_, nrow(x))
  for (h in 0:23) {
    i <- which(d$hour == h); s <- d[i]
    B <- cbind(model.matrix(~ 0 + factor(month), s), wk = as.numeric(s$dow >= 5), hol = s$hol, t = s$t, tmin = s$tmin, tmax = s$tmax)
    P <- poly2(B)
    tr <- s$date <= train_end & !in_covid(s$date) & !(s$year %in% exclude)   # training days: up to 2020, lockdown and left-out year excluded
    mu <- colMeans(P[tr, , drop = FALSE]); sdv <- apply(P[tr, , drop = FALSE], 2, sd); keep <- sdv > 0
    Z <- sweep(sweep(P[, keep, drop = FALSE], 2, mu[keep]), 2, sdv[keep], "/")
    set.seed(0); folds <- sample(rep(1:10, length.out = sum(tr)))
    cv <- cv.glmnet(Z[tr, ], s$y[tr], foldid = folds, nlambda = 50, lambda.min.ratio = 1e-3, standardize = FALSE)
    err[use[i]] <- s$y - as.numeric(predict(cv, Z, s = "lambda.1se"))
  }
  err
}
# Run a list of prediction tasks side by side. Each task: list(key, load column, temperature column, holiday column,
# years to leave out). Returns the error vectors, named by key.
run_lasso <- function(x, tasks, ...) {
  out <- mclapply(tasks, function(tk) lasso_errors(x, tk$load, tk$temp, tk$hol, tk$exclude, ...), mc.cores = CORES)
  bad <- vapply(out, function(e) !is.numeric(e), logical(1))
  if (any(bad)) stop("LASSO task failed: ", paste(vapply(tasks[bad], `[[`, "", "key"), collapse = ", "), "\n", out[bad][[1]])
  setNames(out, vapply(tasks, `[[`, "", "key"))
}


# =====================================================================================================================
# 4  ESTIMATORS USED BY SEVERAL CHAPTERS
# ---------------------------------------------------------------------------------------------------------------------
# 4a The fixed-effects regression (the paper's Equation 4, without an instrument because the dose is set by the
#    regulator). Stack the Spanish and the Portuguese prediction errors and regress them on the dose, which is zero for
#    Portugal and outside the window:
#
#        error = eta * dose + [hour x day type x country] + [hour x day type x month] + [day type x country x month]
#
#    The bracketed terms are fixed effects (a separate mean for every combination). They remove each country's usual
#    hourly profile, anything that hit both countries in a given month and hour, and each country's level in a month.
#    What is left to explain the errors is the within-day pattern of the dose: did Spanish demand fall in the hours
#    whose price rose, relative to Portugal? eta is then an elasticity. "Day type" is working day vs weekend/holiday,
#    each country by its own holidays. Standard errors are clustered by country x month.
#    Several series (e.g. tariffs 6.2, 6.3, 6.4) can be stacked into one regression, each with its own Portugal block
#    and its own fixed effects, so that eta is one pooled elasticity.
# =====================================================================================================================
stack_rows <- function(x, ek, ec, mask, j = 0L) {   # ek: Spanish errors, ec: Portuguese errors, j: series number
  k <- mask & !is.na(ek) & !is.na(ec)
  d <- x[k]
  s <- rbind(d[, .(area = 2L * j,      src = rid, date, hour, wk = as.integer(weekend))][, e := ek[k]],
             d[, .(area = 2L * j + 1L, src = rid, date, hour, wk = as.integer(dow >= 5 | hol_pt == 1))][, e := ec[k]])
  s[, ym := paste0(j, "_", format(date, "%Y-%m"))]
}
eta_fit <- function(stacks, doses) {   # doses: one vector per stack, indexed by panel row id, zero outside the window
  s <- rbindlist(Map(function(st, dp) copy(st)[, dose := fifelse(area %% 2L == 0L, dp[src], 0)], stacks, doses))
  s[, cl := paste(area, ym)]
  m <- feols(e ~ dose | hour^wk^area + hour^wk^ym + wk^area^ym, data = s, cluster = ~cl, ssc = ssc(K.adj = FALSE, G.adj = TRUE))
  c(eta = unname(coef(m)["dose"]), se = unname(se(m)["dose"]))
}

# ---------------------------------------------------------------------------------------------------------------------
# 4b The placebo-summer tests. One 2021 estimate and S placebo estimates, one per pre-reform summer.
#    MEAN NULL: without a reform, 2021 would look like an average placebo summer. Effect = 2021 minus the placebo mean;
#      it is tested as a new draw from the placebo distribution (prediction t-test, S - 1 degrees of freedom,
#      one-sided: the theory predicts a fall).
#    TREND NULL: the placebo values may drift over the years (for large industry they fall by about 0.04 a year; the
#      cause is not known, and self-generation by solar has been ruled out as the main one). Then the no-reform
#      value for 2021 is the straight line through the placebo years extended to 2021 (S - 2 degrees of freedom).
#    The two nulls bracket the answer; the thesis reports both.
#    Worked example (the pooled large-industry numbers of the registered run): placebo estimates +0.23, +0.22, +0.18,
#      +0.10, +0.02, +0.10 and a 2021 estimate of -0.18. Mean null: effect = -0.18 - 0.14 = -0.32. Trend null: the
#      placebos fall by about 0.04 a year, so the line predicts about -0.03 for 2021 and the effect is -0.15.
# ---------------------------------------------------------------------------------------------------------------------
mean_null <- function(real, pl) {
  S <- length(pl); m <- mean(pl); s <- sd(pl); se <- s * sqrt(1 + 1 / S); q <- qt(0.975, S - 1)
  list(effect = real - m, p = pt((real - m) / se, S - 1), lo = real - m - q * se, hi = real - m + q * se,
       placebo_mean = m, p_rank = (1 + sum(pl <= real)) / (1 + S))
}
trend_null <- function(real, pl, years, at = 2021) {
  S <- length(pl); xc <- years - mean(years); b <- sum(xc * pl) / sum(xc^2)
  yhat <- mean(pl) + b * (at - mean(years))
  se_e <- sqrt(sum((pl - mean(pl) - b * xc)^2) / (S - 2))
  se <- se_e * sqrt(1 + 1 / S + (at - mean(years))^2 / sum(xc^2)); q <- qt(0.975, S - 2)
  list(effect = real - yhat, p = pt((real - yhat) / se, S - 2), lo = real - yhat - q * se, hi = real - yhat + q * se, yhat = yhat, slope = b)
}
# The placebo window of summer Y: same length as the 2021 window and starting on the same weekday, at the date nearest
# 1 June of Y. Then working days and weekends fall alike in every window.
aligned <- function(y) {
  k <- round(as.numeric(REFORM - D(sprintf("%d-06-01", y))) / 7)
  a <- REFORM - 7 * k
  c(a, a + as.numeric(WIN_END - REFORM))
}
say("[4] estimators defined")


# =====================================================================================================================
# 5  CHAPTER 6: HOUSEHOLDS AND SMALL CONSUMERS (E0, LOW VOLTAGE)
# =====================================================================================================================
results <- list()   # collects every headline number: list(section, quantity, R value, Python value)
add <- function(section, quantity, r, py = NA_real_) results[[length(results) + 1L]] <<- data.table(section, quantity, R = r, Python = py)
py_csv <- function(p) { f <- file.path(ROOT, "outputs/tables", p); if (file.exists(f)) fread(f) else NULL }

# ---------------------------------------------------------------------------------------------------------------------
# 5A Replication of Enrich, Li, Mizrahi and Reguant (2024), Table 6 and the Wald ratios.
#    Sample: E0 against Portugal, 2018 - 2021, prediction models trained on 2018-2020 (lockdown out).
#    (i) Triple difference (DDD) of the errors: [evening peak 18-21h minus night 0-7h] on working days, minus the same on
#        weekends (where evening and night are in the same cheap period, so their relative price did not change),
#        June-September 2021, Spain minus Portugal.
#    (ii) Wald ratio: that fall in evening demand divided by the rise in the evening price relative to the night price.
#        It is an elasticity computed by hand.
#    (iii) Equation 4 as in the paper: the error regressed on the log of the actual regulated retail price (PVPC), with the
#        regulated charge as the instrument (two-stage least squares), fixed effects of the paper's columns 1-4 (column
#        3's temperature control is ours: heating and cooling degree hours by hour and day type).
#        Column 4 compares hours within the same day and is the one the thesis quotes.
# ---------------------------------------------------------------------------------------------------------------------
say("[5A] replication of Enrich et al.: building the 2018-2021 panel and fitting 48 prediction models ...")
OLD20 <- 44                 # the old flat regulated charge used by the paper, EUR/MWh
LAST_R <- D("2021-12-31")
xr <- build_panel(1201, "2017-12-31", LAST_R)
er <- run_lasso(xr, list(list(key = "es", load = "load_es", temp = "temp_es", hol = "hol_es", exclude = integer(0)),
                         list(key = "pt", load = "load_pt", temp = "temp_pt", hol = "hol_pt", exclude = integer(0))))
xr[, `:=`(e_es = er$es, e_pt = er$pt)]

# (i) DDD of the errors
w <- xr[date >= REFORM & date <= D("2021-09-30") & (hour < 8 | hour %in% 18:21)]
w[, `:=`(err = e_es - e_pt, cell = paste(ifelse(hour < 8, "off", "peak"), ifelse(weekend, "wknd", "work"), sep = "_"))]
m <- feols(err ~ 0 + i(cell), data = w, cluster = ~ format(date, "%G-%V"), ssc = ssc(K.adj = FALSE, G.adj = FALSE))
b <- coef(m); names(b) <- sub("cell::", "", names(b)); V <- vcov(m); dimnames(V) <- list(names(b), names(b))
cw <- c(peak_work = 1, off_work = -1, peak_wknd = -1, off_wknd = 1)[names(b)]
ddd_lasso <- sum(cw * b); ddd_lasso_se <- sqrt(drop(t(cw) %*% V %*% cw))

# The regulated retail price by hour from ESIOS: PVPC (1013 before the reform, 1001 after) and the regulated charge (1876).
esios_local <- function(i) {
  d <- rd(sprintf("data/esios/esios_%d.parquet", i))
  # peninsula ("Peninsula") or national ("Espana") rows; matched on the first letters so that the accented names work
  # under any locale
  d <- d[grepl("^Pen|^Espa", geo_name)][!duplicated(utc_timestamp)][order(utc_timestamp)]
  lc <- local_clock(d$utc_timestamp, "Europe/Madrid")
  o <- data.table(date = lc$date, hour = lc$hour, v = d$value)[!duplicated(data.table(lc$date, lc$hour))]
  setnames(o, "v", paste0("v", i))
}
# (ii) Wald ratios. Numerator: the DDD of the errors, and an OLS triple difference of ln(Spain) - ln(Portugal) (variant
#      V2: hour, weekday and month effects, January-May 2021 left out). Denominator: the change in the log price of the
#      evening relative to the night, working days June-September 2021, new regime minus the old flat charge.
q <- merge(esios_local(1001), esios_local(1876), by = c("date", "hour"))
q <- q[date >= REFORM & date <= D("2021-09-30") & dow0(date) < 5 & (hour < 8 | hour %in% 18:21)]
q[, `:=`(E = v1001 - v1876, blk = ifelse(hour < 8, "n", "b"))]
dd <- dcast(q[, .(E = mean(E), ch = mean(v1876)), by = .(date, blk)], date ~ blk, value.var = c("E", "ch"))
dln <- mean(log((dd$E_b + dd$ch_b) / (dd$E_n + dd$ch_n)) - log((dd$E_b + OLD20) / (dd$E_n + OLD20)))
o <- xr[date <= D("2021-09-30") & !in_covid(date) & (hour < 8 | hour %in% 18:21)]
o <- o[!(date >= D("2021-01-01") & date <= D("2021-05-31"))]
o[, `:=`(dl = log(load_es) - log(load_pt), cell = paste(ifelse(hour < 8, "off", "peak"), ifelse(weekend, "wknd", "work"), sep = "_"),
         post = as.numeric(date >= REFORM), wkid = format(date, "%G-%V"))]
for (cc in c("peak_work", "off_work", "peak_wknd", "off_wknd")) o[, (paste0("p_", cc)) := post * (cell == cc)]
mo <- feols(dl ~ i(hour) + i(dow) + i(month) + i(cell) + p_peak_work + p_off_work + p_peak_wknd + p_off_wknd, data = o,
            cluster = ~wkid, ssc = ssc(K.adj = FALSE, G.adj = FALSE))
cw2 <- c(p_peak_work = 1, p_off_work = -1, p_peak_wknd = -1, p_off_wknd = 1)
ddd_ols <- sum(cw2 * coef(mo)[names(cw2)])

# (iii) Equation 4, columns 1-4 (two-stage least squares; price instrumented by ln(charge + pre-reform energy cost)).
pr <- Reduce(function(a, b) merge(a, b, by = c("date", "hour"), all = TRUE), list(esios_local(1013), esios_local(1001), esios_local(1876)))
pr[, post := date >= REFORM]
pr[, `:=`(price = fifelse(post, v1001, v1013), charge = fifelse(post, v1876, OLD20))]
ebar_pre <- pr[date >= D("2019-01-01") & date <= D("2021-05-31"), mean(v1013 - OLD20, na.rm = TRUE)]
d4 <- xr[((date >= D("2018-01-01") & date <= D("2020-12-31")) | (date >= REFORM & date <= LAST_R)) & !in_covid(date)]
d4 <- merge(d4, pr[, .(date, hour, price, charge)], by = c("date", "hour"), all.x = TRUE)
s4 <- rbind(d4[, .(area = 0L, date, hour, wk = as.integer(weekend), e = e_es, lnp = log(price), z = log(charge + ebar_pre), hdh = pmax(18 - temp_es, 0), cdh = pmax(temp_es - 18, 0))],
            d4[, .(area = 1L, date, hour, wk = as.integer(dow >= 5 | hol_pt == 1), e = e_pt, lnp = 0, z = 0, hdh = pmax(18 - temp_pt, 0), cdh = pmax(temp_pt - 18, 0))])
s4 <- s4[complete.cases(e, lnp, z)]
s4[, `:=`(ym = format(date, "%Y-%m"), moy = month(date), hw = hour * 2L + wk)]
s4[, cl := paste(area, ym)]
fe1 <- "hour^wk^area + hour^wk^ym"; fe2 <- paste(fe1, "+ hour^wk^area^moy"); fe4 <- paste(fe2, "+ wk^area^ym")
fit4 <- function(fe, ctrl = "1") feols(as.formula(sprintf("e ~ %s | %s | lnp ~ z", ctrl, fe)), data = s4, cluster = ~cl, ssc = ssc(K.adj = FALSE, G.adj = TRUE))
cols <- list(fit4(fe1), fit4(fe2), fit4(fe2, "i(hw, hdh) + i(hw, cdh)"), fit4(fe4, "i(hw, hdh) + i(hw, cdh)"))

py <- py_csv("tou_elasticity_paper.csv")
for (k in 1:4) add("6 replication", sprintf("Equation 4, column %d: elasticity", k), coef(cols[[k]])[["fit_lnp"]],
                   if (!is.null(py)) py[col == k, eta][1] else NA)
add("6 replication", "Wald ratio, OLS triple difference", ddd_ols / dln, -0.086)
add("6 replication", "Wald ratio, LASSO triple difference", ddd_lasso / dln, -0.062)
say("     DDD of errors %.4f (se %.4f); price change %.3f; Wald %.3f (OLS) / %.3f (LASSO); column 4 %.3f",
    ddd_lasso, ddd_lasso_se, dln, ddd_ols / dln, ddd_lasso / dln, coef(cols[[4]])[["fit_lnp"]])

# ---------------------------------------------------------------------------------------------------------------------
# 5B E0 against six placebo summers (the E0 elasticity the thesis quotes, -0.11).
#    The fixed-effects regression of section 4a: the error on the regulator's price change (section 2), by OLS (no
#    instrument, unlike 5A(iii)). Prediction models are trained on 2014-2020 rather than 2018-2020, and 2021 is judged
#    against the placebo summers 2014-2019, each predicted by a model trained without its own year. The panel therefore
#    starts in 2014.
# ---------------------------------------------------------------------------------------------------------------------
say("[5B] six-summer panel 2014-2021 and the prediction models for E0, large industry and Portugal ...")
X6 <- build_panel(1201, "2013-12-31", WIN_END)
# The Spanish series used in sections 5B and 6A. 6.2 is measured on E3 (36-72.5 kV, indicator 1204), which covers the
# same customers throughout 2014-2026; the 6.2 tariff series itself (1216) adds the 30-36 kV customers from October 2018.
SER6 <- list(E0 = list(ids = 1201, tariff = NA), T62 = list(ids = 1204, tariff = "6.2"),
             T63 = list(ids = 1217, tariff = "6.3"), T64 = list(ids = 1218, tariff = "6.4"))
for (n in names(SER6)) X6[esios_load(SER6[[n]]$ids), on = .(date, hour), (paste0("load_", n)) := i.v]

# Data gate (as in Python): a series is used in a year of 2014-2017 only if no hour is missing in any month of that
# year; 2018-2020 are not gated. E0, 6.2, 6.3 and 6.4 all pass. Years outside the clean years (and 2013) are blanked
# before the predictions.
clean <- lapply(names(SER6), function(n) {
  col <- paste0("load_", n)
  gaps <- X6[year %in% 2014:2017, .(n = .N, have = sum(!is.na(get(col)))), by = .(year, month)][n > have, unique(year)]
  setdiff(2014:2020, gaps)
})
names(clean) <- names(SER6)
for (n in names(SER6)) X6[!(year %in% c(clean[[n]], 2021L)), (paste0("load_", n)) := NA_real_]
say("     clean years: %s", paste(sprintf("%s %s", names(clean), sapply(clean, function(v) paste(range(v), collapse = "-"))), collapse = "; "))

tasks <- list()
for (n in names(SER6)) for (ex in c(0L, intersect(SUMMERS, clean[[n]])))
  tasks[[length(tasks) + 1L]] <- list(key = paste0(n, "|", ex), load = paste0("load_", n), temp = "temp_es", hol = "hol_es", exclude = if (ex) ex else integer(0))
for (ex in c(0L, SUMMERS))
  tasks[[length(tasks) + 1L]] <- list(key = paste0("PT|", ex), load = "load_pt", temp = "temp_pt", hol = "hol_pt", exclude = if (ex) ex else integer(0))
ERR <- run_lasso(X6, tasks)   # key "E0|0": trained on all clean years; "E0|2017": trained without 2017; etc.
say("     %d prediction models x 24 hours done (%.1f min since start)", length(tasks), as.numeric(Sys.time() - t0, units = "mins"))

# The dose of every panel row, and the masks
CAL6 <- calendar(X6$date)
ci <- CAL6[X6, on = .(date, hour), which = TRUE]
DOSE <- list(E0 = dose_E0(CAL6, E_BAR)[ci])
for (n in c("T62", "T63", "T64")) DOSE[[n]] <- dose_firm(CAL6, SER6[[n]]$tariff, E_BAR)[ci]
pre   <- X6$year %in% 2014:2020 & !in_covid(X6$date)     # the pre-reform sample
win21 <- X6$date >= REFORM & X6$date <= WIN_END          # the treated window
in_win <- function(y) { a <- aligned(y); X6$date >= a[1] & X6$date <= a[2] }

# eta for a set of series in summer `yr` (2021, or a placebo year)
eta_year <- function(names_, yr) {
  key <- if (yr == 2021) "0" else as.character(yr)
  mask <- if (yr == 2021) pre | win21 else pre
  w <- if (yr == 2021) win21 else in_win(yr)
  stacks <- lapply(seq_along(names_), function(j) stack_rows(X6, ERR[[paste0(names_[j], "|", key)]], ERR[[paste0("PT|", key)]], mask, j - 1L))
  eta_fit(stacks, lapply(names_, function(n) DOSE[[n]] * w))
}
e0_years <- c(2021L, intersect(SUMMERS, clean$E0))
e0 <- sapply(e0_years, function(y) eta_year("E0", y)["eta"]); names(e0) <- e0_years
e0_test <- mean_null(e0[["2021"]], e0[-1])
py <- py_csv("tou_industry_six_summer_summary.csv")
add("6 E0", "E0 elasticity, 2021", e0[["2021"]], if (!is.null(py)) py[series == "E0", eta_2021] else NA)
add("6 E0", "E0 effect against the placebo mean", e0_test$effect, if (!is.null(py)) py[series == "E0", eta_2021 - placebo_mean] else NA)
add("6 E0", "E0 one-sided p, mean null", e0_test$p, if (!is.null(py)) py[series == "E0", p_t] else NA)
say("     E0: 2021 %.3f; placebos %s; effect %.3f, p %.3f", e0[["2021"]], paste(sprintf("%+.3f", e0[-1]), collapse = " "), e0_test$effect, e0_test$p)


# =====================================================================================================================
# 6  CHAPTER 7: FIRMS
# =====================================================================================================================
# ---------------------------------------------------------------------------------------------------------------------
# 6A Large industry: the elasticity to the regulated per-period price (thesis: -0.15 trend null to -0.32 mean null).
#    One pooled regression over tariffs 6.2, 6.3 and 6.4 (section 4a), dose = full regulated price including the power
#    term (section 2), in 2021 and in each placebo summer; then the mean and trend nulls of section 4b.
# ---------------------------------------------------------------------------------------------------------------------
say("[6A] large industry, pooled 6.2 (E3) + 6.3 + 6.4 ...")
POOL <- c("T62", "T63", "T64")
pool <- sapply(c(2021L, SUMMERS), function(y) eta_year(POOL, y)["eta"]); names(pool) <- c(2021L, SUMMERS)
pool_mean  <- mean_null(pool[["2021"]], pool[-1])
pool_trend <- trend_null(pool[["2021"]], pool[-1], SUMMERS)
py <- py_csv("six_two_e3/step3/tou_tariff_drift_step3.csv"); pyp <- if (!is.null(py)) py[series == "pool"] else NULL
add("7 large industry", "pooled elasticity, 2021", pool[["2021"]], if (!is.null(pyp)) pyp$eta_2021 else NA)
add("7 large industry", "effect, mean null", pool_mean$effect, if (!is.null(pyp)) pyp$mean_effect else NA)
add("7 large industry", "one-sided p, mean null", pool_mean$p, if (!is.null(pyp)) pyp$mean_p else NA)
add("7 large industry", "effect, trend null", pool_trend$effect, if (!is.null(pyp)) pyp$trend_effect else NA)
add("7 large industry", "one-sided p, trend null", pool_trend$p, if (!is.null(pyp)) pyp$trend_p else NA)
say("     2021 %.3f; placebos %s; mean null %.3f (p %.3f); trend null %.3f (p %.3f)", pool[["2021"]],
    paste(sprintf("%+.3f", pool[-1]), collapse = " "), pool_mean$effect, pool_mean$p, pool_trend$effect, pool_trend$p)

# ---------------------------------------------------------------------------------------------------------------------
# 6B-6D Cell designs: no prediction step, no Portugal. Only the shape of the day.
#    For each summer, each hour's demand on working days is expressed as a share of that day's mean (100 = average hour).
#    These shares are averaged into cells (part of summer x hour of day). The reform changed each cell's price period
#    by d steps (d = old period number minus new period number; d = +1 means one step dearer). If firms respond, the
#    hours that became dearer lose share in 2021 compared with the same hours in pre-reform summers.
#    Worked example: if the 19h cell of July has share 104 in the placebo summers and the reform made it 1 step dearer
#    (old P2, new P1), a slope of -1.0 per step predicts a 2021 share of about 103.
# ---------------------------------------------------------------------------------------------------------------------
working_day <- function(d) dow0(d) < 5 & !(d %in% HOL_ES) & !(month(d) == 1 & mday(d) == 6)
part_of <- function(d, june_split) {
  p <- sprintf("%02d", month(d))
  if (june_split) p[month(d) == 6] <- fifelse(mday(d[month(d) == 6]) <= 15, "06a", "06b")
  p
}
SUMMER21 <- seq(D("2021-06-01"), D("2021-09-30"), by = "day")
CAL21 <- calendar(SUMMER21)[working_day(date)]
d_table <- function(june_split) CAL21[, .(d = mean(old6 - new6)), by = .(part = part_of(date, june_split), hour)]  # same for 6.1-6.4
# Shares of one series in one summer (June-September of year y), by cell, with the cell's d.
summer_cells <- function(load, y, june_split, series = "x") {
  f <- load[date >= D(sprintf("%d-06-01", y)) & date <= D(sprintf("%d-09-30", y))]
  f <- f[date %in% f[, .N, by = date][N == 24, date]][working_day(date)]   # complete working days only
  f[, s := 100 * v / mean(v), by = date]
  c <- f[, .(s = mean(s)), by = .(part = part_of(date, june_split), hour)]
  c[d_table(june_split), on = .(part, hour), d := i.d][, series := series][]
}
# Slope of share on d: with hour effects (each hour its own level; per series when pooled) or with one intercept.
cell_slope <- function(c, form) {
  if (form == "fe") coef(lm(s ~ 0 + factor(paste(series, hour)) + d, data = c))[["d"]] else coef(lm(s ~ d, data = c))[["d"]]
}

# 6B Reduced form for large industry (thesis: -1.0 point of daily share per one-step dearer period, p 0.0001).
#    Here d is averaged by month and hour and the shares are fractions of the daily mean. 2021's shares are compared
#    with the mean of the six placebo summers (2014-2019), each placebo summer's with the mean of the other five. As in the Python run, 6.2 is the tariff series (1216).
say("[6B] large-industry reduced form ...")
rk <- CAL21[, .(d = mean(old6 - new6)), by = .(m = month(date), hour)]
rf_cells <- rbindlist(lapply(c(1216, 1217, 1218), function(i) {
  l <- esios_load(i)[month(date) %in% 6:9 & dow0(date) < 5 & !(date %in% HOL_ES)]
  l[, s := v / mean(v), by = date]
  l[, .(s = mean(s)), by = .(y = year(date), m = month(date), hour)][, id := i]
}))
C <- dcast(rf_cells, id + m + hour ~ y, value.var = "s")[rk, on = .(m, hour)]
rf_slope <- function(col, others) { dev <- C[[as.character(col)]] - rowMeans(C[, as.character(others), with = FALSE]); coef(lm(dev ~ C$d))[[2]] }
rf_real <- rf_slope(2021, SUMMERS)
rf_pl <- sapply(SUMMERS, function(y) rf_slope(y, setdiff(SUMMERS, y)))
rf_test <- mean_null(rf_real, rf_pl)
add("7 large industry", "reduced form, points of daily share per period step", 100 * rf_real, -1.00)
add("7 large industry", "reduced form, one-sided p", rf_test$p, 0.0001)
say("     slope %.2f points per step (placebos %s), p %.5f", 100 * rf_real, paste(sprintf("%+.2f", 100 * rf_pl), collapse = " "), rf_test$p)

# 6C Medium firms (E1 + E2, indicators 1202 + 1203: 1-36 kV, mostly tariff 6.1TD; the 30-36 kV part is 6.2TD, which
#    has the same period calendar), summer 2021 (thesis: -0.175 points per step).
#    Cells: five parts of the summer (1-15 June, 16-30 June, July, August, September) x 24 hours; hour effects.
#    Placebo summers 2014, 2017, 2018, 2019: E1 and E2 are incomplete at the source in 2015 and 2016.
say("[6C/6D] medium firms and persistence ...")
MF_PL <- c(2014L, 2017L, 2018L, 2019L); POST <- 2022:2025
mf_load <- esios_load(c(1202, 1203))
mf_cells <- lapply(c(MF_PL, 2021L, POST), function(y) summer_cells(mf_load, y, TRUE, "E1+E2")); names(mf_cells) <- c(MF_PL, 2021L, POST)
mf_b <- sapply(mf_cells, cell_slope, form = "fe")
mf21 <- mean_null(mf_b[["2021"]], mf_b[as.character(MF_PL)])
py <- py_csv("mf_period_calendar_estimate.csv"); pym <- if (!is.null(py)) py[V1 == "main (hour FE)"] else NULL
add("7 medium firms", "2021 effect, points per step (mean null)", mf21$effect, if (!is.null(pym)) pym$effect else NA)
add("7 medium firms", "2021 one-sided p, mean null", mf21$p, if (!is.null(pym)) pym$p_mean else NA)

# 6D Persistence 2022-2025 (thesis: medium firms -0.283 points per step, elasticity -0.025; large industry -0.136).
#    The mean of the four post-reform summers against the placebo summers: effect = mean(post) - mean(placebo), with
#    standard error s * sqrt(1/K + 1/S) (K = 4 post summers, S placebo summers). The d of every post summer is the 2021
#    one: the calendar has not changed since.
#    Elasticity equivalent: the effect in points per step, divided by the mean share (s-bar, hours 8-23 of the placebo
#    summers, to make it a proportion) and by the change in ln price per step (d-bar, computed from the tariff tables at
#    E = 100.81 EUR/MWh, the registered value).
post_test <- function(b, pl_years) {
  pl <- b[as.character(pl_years)]; post <- b[as.character(POST)]
  S <- length(pl); K <- length(post); eff <- mean(post) - mean(pl); se <- sd(pl) * sqrt(1 / K + 1 / S)
  list(effect = eff, p = pt(eff / se, S - 1))
}
E_REG <- 100.81
dbar_of <- function(cells_d, fe) {   # slope of the cell's ln price change on its d (within hour if fe)
  if (fe) { cells_d[, `:=`(dd = d - mean(d), dp = dlnp - mean(dlnp)), by = hour] } else { cells_d[, `:=`(dd = d - mean(d), dp = dlnp - mean(dlnp))] }
  cells_d[, sum(dd * dp) / sum(dd^2)]
}
CAL21[, dlnp61 := dose_firm(CAL21, "6.1", E_REG)]
DBAR_MF <- dbar_of(CAL21[, .(d = mean(old6 - new6), dlnp = mean(dlnp61)), by = .(part = part_of(date, TRUE), hour)], fe = TRUE)
DBAR_LI <- dbar_of(rbindlist(lapply(c("6.2", "6.3", "6.4"), function(tar)
  CAL21[, .(d = mean(old6 - new6), dlnp = mean(dose_firm(.SD, tar, E_REG))), by = .(m = month(date), hour), .SDcols = c("new6", "old6")])), fe = FALSE)
sbar <- function(cells, years) mean(sapply(as.character(years), function(y) cells[[y]][hour >= 8, mean(s)]))

mf_post <- post_test(mf_b, MF_PL)
mf_elas <- mf_post$effect / sbar(mf_cells, MF_PL) / DBAR_MF
py <- py_csv("firm_persistence.csv"); pys <- py_csv("firm_persistence_summary.csv")
pyv <- function(g, col) if (!is.null(py)) py[group == g & part == "A" & statistic == "main"][[col]] else NA
add("7 persistence", "medium firms 2022-25, points per step", mf_post$effect, pyv("medium", "effect"))
add("7 persistence", "medium firms 2022-25, one-sided p", mf_post$p, pyv("medium", "p"))
add("7 persistence", "medium firms 2022-25, elasticity equivalent", mf_elas,
    if (!is.null(pys)) pys[group == "medium" & part == "A", elasticity_equivalent] else NA)

# Large industry: tariffs 6.2 (series 1216, as in the Python run), 6.3, 6.4; four parts (June undivided); one intercept,
# pooled over the three series; placebo summers 2014-2019.
li_loads <- lapply(c(1216, 1217, 1218), esios_load); names(li_loads) <- c(1216, 1217, 1218)
li_cells <- lapply(c(SUMMERS, POST), function(y) rbindlist(lapply(names(li_loads), function(i) summer_cells(li_loads[[i]], y, FALSE, i))))
names(li_cells) <- c(SUMMERS, POST)
li_b <- sapply(li_cells, cell_slope, form = "int")
li_post <- post_test(li_b, SUMMERS)
li_elas <- li_post$effect / sbar(li_cells, SUMMERS) / DBAR_LI
add("7 persistence", "large industry 2022-25, points per step", li_post$effect, pyv("large", "effect"))
add("7 persistence", "large industry 2022-25, one-sided p", li_post$p, pyv("large", "p"))
add("7 persistence", "large industry 2022-25, elasticity equivalent", li_elas,
    if (!is.null(pys)) pys[group == "large" & part == "A", elasticity_equivalent] else NA)
say("     medium 2021 %.3f; medium 2022-25 %.3f (elasticity %.3f, d-bar %.4f); large 2022-25 %.3f (elasticity %.3f, d-bar %.4f)",
    mf21$effect, mf_post$effect, mf_elas, DBAR_MF, li_post$effect, li_elas, DBAR_LI)


# =====================================================================================================================
# 7  R BESIDE PYTHON
# ---------------------------------------------------------------------------------------------------------------------
# Python values are read from the committed output tables (outputs/tables/...). The two numbers the Python runs only
# printed (the Wald ratios and the reduced form) are typed in from paper/numbers.tex and the design notes.
# =====================================================================================================================
out <- rbindlist(results)
out[, gap := R - Python]
fwrite(out, file.path(ROOT, "outputs/tables/thesis_core_R.csv"))
print(out[, .(section, quantity, R = round(R, 4), Python = round(Python, 4), gap = round(gap, 4))], row.names = FALSE)
say("\nWritten outputs/tables/thesis_core_R.csv (%.1f min).", as.numeric(Sys.time() - t0, units = "mins"))
