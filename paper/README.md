# Thesis (LaTeX)

- `revision.md` — triage of every research thread and the outline the chapters follow.
- `main.tex` — the document; `chapters/` main text (counted), `appendix/` (not counted).
- `numbers.tex` — headline numbers as macros, each with its source spec. Change a number only when its source changes.
- `figures/` — figures used by the text. `\fig{file}{caption}{label}` shows a placeholder until the file exists.
- `references.bib` — biblatex/biber, author–year.
- `metadata.tex` — cover-page fields (name, Matrikelnummer, examiner, supervisor, date, faculty).
- `frontmatter/` — LMU cover page and declaration, typeset from the templates in `../Organizational/`, and the
  required "Overview of tools used" (every generative model, how, how much, what for — to be completed by the author).
  A signed scan saved as `frontmatter/declaration-signed.pdf` (git-ignored) replaces the typeset declaration.

```bash
make            # build/main.pdf, with the grey plan boxes
make count      # main-text characters vs the 60,000–120,000 limit and per-chapter budgets
make submission MATRIKEL=12345678 NAME=First-Last   # ISC-named PDF, plan boxes hidden, warns above 11 MB
```

## Overleaf

Write in Overleaf; this folder stays the master copy. Without Overleaf premium there is no git link, so the two are
kept in step with zip downloads by `scripts/build/overleaf_sync.py` (three-way: here, Overleaf, last sync).

```bash
make overleaf-pack     # once: build/overleaf-upload.zip -> Overleaf "New project > Upload project"; commit .overleaf-base/
make overleaf-pull     # Overleaf "Menu > Download > Source" first; takes the newest such zip in ~/Downloads
make overleaf-status   # files changed here (tables, figures, ...) to upload to Overleaf
```

- **Text** (chapters, appendix, `main.tex`, `references.bib`, ...) is best edited in Overleaf. Edits made on both sides
  are merged; where the same lines changed, both versions are kept between `<<<<<<<` markers to resolve by hand.
- **Generated files** (`tables/`, `figures/`, `numbers_tariff.tex`) are written by scripts here and only uploaded to
  Overleaf; an Overleaf edit to one is reported, never copied back. Change the script instead.
- `pull` needs a clean `paper/` and only changes the working tree: review `git diff -- paper`, then commit
  (including `.overleaf-base/` and `.overleaf-sync.json`, the record of what Overleaf holds). A zip from another
  project, or older than the last one pulled, is refused; deletions are only reported, never carried out.
- Not sent to Overleaf: `latexmkrc`, `Makefile`, `README.md`, `revision.md`, `build/`.
- With Overleaf premium (planned for the last month) the same folder can be linked by git subtree instead.
## Submission (ISC rules, copied from the ISC "Infos zum Studium A–Z" page on 2026-12-04)

- **Deadline: 8 February 2027 (Monday), 12 noon.** The submission day is the due date on the signed registration form
  (in `docs/admin/`, kept out of git).
- Upload the PDF through the ISC web form (https://www.lmu.de/isc/de/elektronische-abgabe-der-abschlussarbeit/) by
  12 noon on that day. No printed copy is needed for now. A successful upload sends an automatic confirmation email.
- **Only the first upload counts.** Re-uploads are ignored, so upload once, the final version.
- Size limit 11 MB (`make submission` warns above it). If the file is larger, contact the ISC before the due date.
- The PDF must contain the signed declaration (ehrenwörtliche Erklärung), in German even for an English thesis
  (`frontmatter/declaration.tex`; a signed scan at `frontmatter/declaration-signed.pdf` is used if present).
- A failed thesis (late, or graded 5.0) may be repeated once at the next regular date, unless the due date falls in
  the 6th subject semester of the Master's, where it counts as the second attempt and cannot be repeated.
- Illness (certified inability to sit exams): the working period can be extended by at most half its length,
  11 weeks for a Master's thesis. A longer need means withdrawing from the topic and taking a new one. Ask the ISC.
