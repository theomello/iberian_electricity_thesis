# Search for a Portuguese low-voltage control series, 2018–2021 (December 2026)

**Status: search only, 2026-12-04. Nothing downloaded into the repo, no email sent, no form submitted.**
Three documents were read in full as text (listed under "What was read"); everything else is from search-result
summaries and is marked *unverified*. Purpose: a Portuguese series for 2018–2021 by voltage level or customer
segment, ideally low voltage (BT: households and small business), as the control for Spain's 1 June 2021
time-of-use reform. Selection rule stays as decided: any new control is chosen **only by its 2018–19 placebo
spread**, criteria pre-registered before the data are seen; never by the post-reform effect.

## Recommendation in one paragraph

**One candidate is worth a request: the E-REDES low-voltage metering sample behind the regulated load profiles.**
E-REDES (the mainland distributor, called EDP Distribuição until January 2021) keeps a stratified random sample
of about six thousand low-voltage normal (BTN, contracted power up to 41.4 kVA: households and small business)
sites with 15-minute remote meters, and hands the readings to a consultant every year to build the profiles. The
2025 report says it used readings **from 1 October 2014 to 30 September 2024, 15-minute, every site**. So the
2018–2021 data exist inside E-REDES. Its refusal of 2026-12-03 answered a request for a *published aggregate
series* by voltage level ("no equivalent series"); it did not address this sample. A narrow request naming the
sample, the profile reports and the 2019–20 diagrams E-REDES already built for ERSE has a real chance. Nothing
else found gives a 2018–2021 within-day BT shape. If the request fails, keep the national-total control as
planned (`paper/revision.md` item 10) and say so in the thesis.

## Ranked candidates

| # | Source | What it is | Period | Resolution | Access | Licence | Downloadable now? | Verdict |
|---|---|---|---|---|---|---|---|---|
| 1 | **E-REDES BTN profile sample** (via the profile reports; consultant "QMETER" writes them) | 15-min readings of a stratified random sample of BTN sites; classes A (>13.8 kVA), B, C (≤13.8 kVA and ≤7,140 kWh/yr, mostly households); also by tariff option (simples, bi-, tri-horária) | Oct 2014 → Sep 2024 (2025 report); 2026 report has ten more years to Sep 2025 | 15-min, site level | **Request** to E-REDES (regulation / profiles team, not open data) and/or ERSE | none stated; would be by agreement | **No** | **Recommend: request the weighted aggregate** |
| 2 | DGEG *Estimativas rápidas do consumo energético* (rapid monthly estimates, COVID monitoring) | Monthly electricity consumption by sector (domestic, services, industry...) | at least 2019–2021 (*unverified*) | monthly | PDFs on dgeg.gov.pt; mirrored copies on apren.pt returned 404 | public | probably, from DGEG | Fallback for a **monthly level** check only; no within-day shape |
| 3 | ERSE *Caracterização da procura de energia elétrica* (annual tariff dossier) | Annual energy and clients by voltage level and market (2018 and 2019 real, 2020 estimate, 2021 forecast, ed. 2021); "rectangularised" annual load diagrams by tariff period per voltage level; BTN typical-week diagrams by tariff option from the E-REDES sample, Apr 2019–Mar 2020 | 2018–2021 (one edition a year, 2009 → 2026) | **annual**; typical weeks | erse.pt PDFs | public | yes | Not a control. Useful for **weights** (BT share of national load, energy share by period) and as proof the sample existed |
| 4 | ERSE monthly market bulletins (`data/erse/boletim_*.pdf`, on disk 2017-12 → 2026-08) | Monthly global consumption (regulated + free market); 12-month annualised free-market consumption by segment (large, industrial, small business, domestic) | 2017-12 → 2026 | monthly; segment figures are 12-month moving sums | on disk | public | yes (on disk) | Weak: segment series are smoothed annualised stocks; no shape |
| 5 | Load profiles (*perfis iniciais* / *perfis finais*) | Initial profiles: fixed ex-ante 15-min shares of annual BTN energy, built from the sample. Final profiles: initial × (observed national system load / forecast national load), published monthly by REN | each year | 15-min | e-redes.pt, REN | public | yes (recent years; 2018–21 files not located) | **Reject.** Initial profiles carry no realised shocks; final profiles add only the national total, which is already the control |
| 6 | REN data hub / *Dados Técnicos* | National consumption (daily balance, 15-min load), annual technical data | 2018 → | 15-min (total), annual | API / PDF | public | yes | Already used (national total); no voltage split |
| 7 | ENTSO-E Transparency | Total load, Portugal | 2015 → | hourly | API | public | yes | No split; same as #6 (known, not re-checked) |
| 8 | Eurostat (`nrg_cb_e`, `nrg_cb_em`) | Annual final consumption by sector; monthly supply totals | 2018 → | annual / monthly total | API | public | yes | No usable split (known, not re-checked) |
| 9 | INE (via dados.gov.pt) | Consumers and consumption by type (domestic, industry...) and municipality, from DGEG | annual | annual | dados.gov.pt | public | yes | Annual only |
| 10 | Academic smart-meter data | InovGrid Évora (Gouveia et al., eceee 2015: 230 households, **2011–2013**); GECAD/Porto Polytechnic Zenodo 5106455 (15 prosumers, **2019 only**); Loureiro cooperative on Mendeley (172 buildings, **2022–23**); SustData (Madeira, not mainland) | outside 2018–21 or tiny | 15-min | open | various | yes | **Reject**: wrong period, too small or not mainland |
| 11 | OMIE retailer schedules (Iberdrola PT, Endesa PT; SU Eletricidade `EDPUC2`) | Day-ahead schedules | 2018 → | hourly | on disk | — | yes | Already checked: track levels, not the within-day shape (`docs/data-reference/eredes-consumption-by-voltage.md`). `EDPUC2` is the existing "regulated unit" control |
| 12 | E-REDES open data | Monthly billed by voltage; 15-min by voltage | 2020-11 → ; 2023-01 → | monthly; 15-min | on disk | CC BY 4.0 | yes | Starts too late; E-REDES refused earlier history 2026-12-03 |
| 13 | Suppliers' own data (EDP Comercial, SU Eletricidade, Endesa, Iberdrola PT) | Their customers' consumption | — | — | no public route found | — | no | Not pursued: commercial data, slower than #1, and a supplier's book changes with switching (2022–23 mass return to the regulated supplier) |

## Detail on the recommended candidate (#1)

**What the documents say** (read in full, quotes translated):
- The ERSE methodology (Diretiva 16/2023, Art. 11–12): profiles are 15-min shares of annual energy; final profiles
  = initial profile × ratio of the *verified* to the *forecast* national system load diagram, which is why the
  published profiles cannot replace the sample. The distributor publishes the next year's profiles by 15 December
  with a justification document, also sent to ERSE.
- The E-REDES justification for 2025 (report QMETERPF202412/002, December 2024): BTN profiles A, B, C built from
  "quarter-hourly readings of the sampled sites", "a ten-year period between 1 October 2014 and 30 September
  2024 (120 consecutive months)". Sample: stratified random sample by region, power class, activity sector and
  consumption class; **6,069 BTN sites** in the 2023 sample (Table 4). Sites were fitted with remote meters giving
  "consumption data in real time". Because of COVID, three data years (Oct 2019 → Sep 2022) were down-weighted.
- ERSE's *Caracterização da procura … 2021* (§12): EDP Distribuição built BTN diagrams **by tariff option** for
  1 April 2019 → 31 March 2020 in a "study characterising and **updating the BTN customer sample**, June 2020".

**What is not known.** Whether the sample panel is stable across 2018–2021 (it was *updated* in June 2020: if
sites were replaced, a weighted aggregate may jump at the update); whether E-REDES keeps weights per year; whether
it will release even an aggregate (the micro data are personal data, an aggregate of thousands of sites is not);
the licence. The 2018–2021 profile reports themselves were not located online (E-REDES's site lists 2024+).

**What to ask for (smallest useful thing).** The sample-weighted *aggregate* (or mean per site) 15-min or hourly
consumption for each BTN class A, B, C — and, if easy, by tariff option — from 2017-10-01 to 2021-12-31, mainland
Portugal, with the number of sites per class per month (to see the June 2020 update). Hourly is enough.

**How it would be used** (pre-register before the data arrive; nothing run): the same per-hour LASSO pipeline as
the national-total and regulated-unit controls, with the 2018–19 placebo spread computed the same way. The series
replaces the control only if its placebo spread is below the current controls' (sd 3.76 regulated unit F, 6.37
national total M) — the threshold to be written down first. A visible break at the June 2020 sample update counts
against it, judged on the pre-reform data only.

## Draft requests (not sent; for the user to send if they choose)

**A. To E-REDES** — to the regulation / commercial relations area or the general contact, *not* the open-data
inbox that answered on 2026-12-03; quote that thread so it is not treated as a repeat.

> Assunto: Pedido de dados agregados da amostra de telecontagem BTN (perfis de consumo), 2017–2021, para tese de mestrado
>
> Exmos. Senhores,
>
> Sou estudante de mestrado na LMU Munique e estou a escrever uma tese sobre a reforma dos períodos horários
> em Espanha de 1 de junho de 2021, usando Portugal continental como grupo de controlo. Agradeço a resposta da
> equipa de Open Data de 3 de dezembro, que esclareceu que não existem séries publicadas de consumo por nível de
> tensão anteriores a 2020-11.
>
> O meu pedido é diferente: os Documentos Justificativos dos Perfis de Consumo (p. ex. o relatório
> QMETERPF202412/002, perfis 2025) indicam que a E-REDES dispõe das leituras quarto-horárias da amostra
> representativa de locais de consumo em BTN de 1 de outubro de 2014 em diante, e o documento da ERSE
> "Caracterização da procura de energia elétrica em 2021" refere diagramas por opção tarifária construídos pela
> então EDP Distribuição a partir dessa amostra (abril 2019 – março 2020).
>
> Seria possível disponibilizar, apenas em forma **agregada** (sem qualquer dado individual):
> 1. o consumo médio ponderado por local (ou o total extrapolado), horário ou quarto-horário, para cada classe
>    de perfil BTN A, B e C, de 1 de outubro de 2017 a 31 de dezembro de 2021;
> 2. se possível, o mesmo por opção tarifária (simples, bi-horária, tri-horária);
> 3. o número de locais na amostra por classe e por mês (para identificar a atualização da amostra de junho de 2020).
>
> Os dados seriam usados apenas para fins académicos, com citação da E-REDES, e posso assinar um acordo de
> utilização. Se a E-REDES não puder ceder estes dados, agradeço que me indiquem se a ERSE ou a entidade que
> elabora os perfis os detém.
>
> Com os melhores cumprimentos,

**B. To ERSE** (only if A fails or in parallel with A, copying the same content; ask whether ERSE received the
sample aggregates with the profile proposals for 2019–2022, and for the 2018–2021 editions of the profile
justification documents).

**C. To REN** — not recommended: REN holds transmission-level and national data only; the only BT-related
product it publishes (final profiles) is derived from the national total.

## What was read, and what was not

Read in full as text (fetched for reading only, kept outside the repo in the session scratchpad):
- ERSE Diretiva 16/2023 (profile methodology) — https://e-redes.pt/sites/eredes/files/2023-12/diretiva-erse-16_2023-perfis-de-consumo-e-de-inje%C3%A7%C3%A3o-na-rede-el%C3%A9trica.pdf
- E-REDES justification of the 2025 profiles (QMETER report) — https://e-redes.pt/sites/eredes/files/2024-12/Documento%20Justificativo%20dos%20Perfis%20de%20Consumo%20e%20Inje%C3%A7%C3%A3o%202025.pdf
- ERSE, Caracterização da procura de energia elétrica em 2021 (and the 2020 edition) — https://www.erse.pt/media/3s2n12jl/caracteriza%C3%A7%C3%A3o-procura-ee-2021.pdf
- One ERSE bulletin on disk (`data/erse/boletim_201906.pdf`).

From search summaries only (*unverified*): DGEG rapid estimates (the apren.pt mirrors return 404; DGEG's own
site not tried), REN data-hub API endpoints (daily balance, production, capacity: no voltage split), INE/dados.gov.pt
series (annual), academic datasets (#10). Not searched: university repositories for theses that used the E-REDES
sample (INESC TEC / FEUP wrote the original profile method, Matos et al. 2005) — a possible indirect route if A fails.
