# Working discussion draft for Overleaf

This is the user-revised Overleaf export and the base for subsequent edits.
Keep the deliberate omissions and `TBD` sections unless asked to develop them.

The numerical basis is the completed **100 replications
per scenario (600 total)** at package commit 1802cc3, using the isolated run
simulations/reruns/2026-11-06-1802cc3/. Original saved ten-replication results
are not used by this draft.

## Read or upload

Upload the contents of this folder to Overleaf and select main.tex with
pdfLaTeX. The older `overleaf-*-draft.zip` archives do not contain these
user revisions. The project uses BibTeX, separate chapter files, generated numerical
tables, and two included PNG figures. It needs no external scripts, R
installation, or shell escape.

The author, supervisor, institution, and university formatting remain
unspecified. The literature review and full DGP/source descriptions are still
draft material; this is a discussion draft, not a completed thesis.

## What changed in this revision (Malka review 1, 24 Nov 2026)

Base: the Overleaf export `Extending_randomForestSRC_to_SupportLeft_Truncated_Survival_Data_TBD.zip`.

- Notation follows the project outline throughout: observed follow-up
  `\widetilde T_i` (was `U_i`), `Y_i(t)` / `Y_i^{LT}(t)`, daughter nodes
  `N_L, N_R` with `Y_L, Y_R, d_L, d_R`, split statistic `U^{LT}, V^{LT}, Z^{LT}`,
  node and ensemble estimates with the `LT` superscript, ensemble mortality
  `\widehat M_i`. Paired errors are `E_r^0` (entry-blind) and
  `E_r^{LT}` (entry-aware); `E_L` clashed with the entry time `L`.
  The AUC marker is now `a_i(t)` (was `M_i(t)`, which clashed with mortality).
- Chapter 2: removed stray chat text pasted into Section 2.1; new
  "Assumptions" section (independent truncation, independent censoring,
  positivity) and how the simulations meet them.
- Chapter 3: ensemble mortality score (package's own concordance risk score)
  defined; concordance section states that the simulations used a different
  score and flags a recheck. "Brier/CRPS" renamed to integrated Brier score
  (IBS) everywhere. Red notes for the two versions (cohort / population) of
  each outcome-based score.
- Chapter 4: clearer fit count (four compared, two only as a check); new
  "Data-generating processes" section with the six models, entry, censoring,
  measured truncation and censoring rates (new Table `tab:censoring`); every
  replication draws new training and test data; source of hyperparameters;
  what "matching seeds" means.
- Section 3.4 rewritten around three evaluation versions (A cohort,
  B time zero, C IPW) with one subsection per metric: risk score,
  concordance, Brier/IBS, AUC, calibration (new, planned).
- Chapter 5: absolute-value tables for concordance, IBS and AUC are now in the
  main text; concordance discussion and red notes on the planned checks and
  outputs (BS(t), AUC(t), calibration).
- References: Zhu and Kosorok (2012), Andersen et al. (1993),
  Kalbfleisch and Prentice (2002).

Hand edits to generated tables: `tables/brier-results.tex` (caption) and
`tables/metric-reductions.tex` (IBS header, caption notation). Running
`generate_results_tables.R` again would undo these until the generator is
updated.

## Regenerate numerical tables

From the repository root, run:

    Rscript docs/thesis/generate_results_tables.R

This only reads the completed isolated result objects. It validates run sizes,
finite scalar scores, zero-entry checks, and matching package provenance, then
generates the tables and run metadata. It does not fit models or rerun
simulations. The previous generate_preliminary_table.R entry point now
forwards to this generator so it cannot silently restore old numbers.
The tables/preliminary-mad.tex filename is also a compatibility redirect.

The figures are copies of the MAD and concordance charts from the same
refreshed summary. Review numerical results, captions, and narrative together
if another run replaces this study.

## Validation and archives

The update is checked against the saved results, with input/figure paths,
cross-references, bibliography keys, and ZIP contents checked locally.
No TeX compiler is installed here, so local PDF compilation was not performed;
compile the uploaded project in Overleaf before circulating a PDF.

The parent directory's `overleaf/` folder and `overleaf-*-draft.zip` files
are earlier versions. The numerical generator targets this working folder;
it does not restore removed chapter text. No Overleaf upload, Git commit,
or GitHub push is performed by these local edits.
