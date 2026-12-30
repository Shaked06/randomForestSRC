# Code TODO: Malka review 1 (started 2026-11-24)

Running list of code work that comes out of the thesis review. Add items as
they come up; tick them when done. Thesis-text work lives in the Overleaf
revision (`docs/thesis/overleaf/review-1-revision/`), not here.

## Three versions of every outcome-based metric

| Version | Data | Target | Method |
|---|---|---|---|
| A. Cohort | Truncated data (training OOB, any real cohort) | People like the cohort | Delayed-entry adjusted metrics |
| B. Time zero | Untruncated, uncensored test set (simulation only) | Source population | Plain metrics, no adjustment |
| C. Population from truncated data | Truncated data (real world) | Source population | IPW for truncation (and censoring) |

Metrics: concordance, Brier score / IBS, AUC(t), calibration.
MAD is already a population measure (true curves at population covariates).

## 1. Concordance risk score and correctness (do first)

- [x] Risk score is now the package's ensemble mortality (RSF `predicted` /
      `predicted.oob`; Cox summed cumulative hazard). The old score
      `rowSums(1 - S)` is still stored as `cindex_A_surv` for comparison.
- [x] Scenario 2 test (pilot, 1 replication): the score is not the cause.
      RSF version-A error 0.2366 -> 0.2376 (mortality) vs 0.2367 -> 0.2385
      (old score). Version B (population) improves: 0.2450 -> 0.2439.
      Full 100-replication comparison comes from the rerun.
- [x] `get.cindex(..., entry =)` equals `survival::concordance(Surv(entry,
      time, status) ~ score, reverse = TRUE)` to 1e-12 on continuous data,
      with and without entry. New test: `tests/entry-time-concordance-survival.R`.
- [x] Upstream comparison: upstream 3.9.7 (commit 30d95e2) vs the fork on the
      same ordinary data: in-sample and OOB survival, CHF, mortality, OOB
      error and test predictions identical (max abs diff 0), scenarios 1
      and 4. Script: `docs/review/repros/upstream-vs-fork.R`.

## 2. Version A: cohort (truncated data, adjusted)

- [x] RSF uses OOB curves; both fits scored with the true entry times.
- [x] Brier curve BS(t) stored per replication (`brier_by_time`).
- [x] Calibration at t* (population median event time), 10 groups,
      delayed-entry KM per group (`calib_A`, `calib_A_groups`).

## 3. Version B: time zero (simulation only)

- [x] `draw_test_time()` added to all six `dgp.R`.
- [x] Test size 2,000 (was 200). Same test sample also used for MAD.
- [x] Plain concordance (all pairs and the version-C window), BS(t)/IBS,
      AUC(t) and mean AUC, calibration.

## 4. Version C: population from truncated data (real-world method)

- [x] Concordance (Hartman et al. 2023) and AUC (Li et al. 2025), with
      pi(t) from Wang's entry distribution and the residual-censoring KM.
      Window: 10th-90th percentile of observed event times.
- [x] Validated with the true risk score on large samples (4 scenarios x 5):
      C agrees with B on the same window within noise
      (`simulations/reruns/2026-11-25-review1/validate_ipw.R`).
- [x] Brier and calibration version C: dropped with the restructure.

## 5. Outputs, rerun, and thesis tables

- [x] New generator `docs/thesis/generate_review1_results.R`: tables for all
      versions, IPW check table, actual-value box plots, calibration plot.
- [x] Rerun `simulations/reruns/2026-11-25-review1` (2026-11-25): 100 reps for
      Scenarios 1-3; cut for the deadline to 20 (Sc. 4) and 12 (Sc. 5-6).
      Zero-entry check in the first 52 reps of Sc. 1 only (option B).
- [x] Topped up Sc. 4-6 to 100 reps (2026-11-28, run-part4-topup.log); reduced results kept in
      results-reduced-deadline/. Tables, figures, Ch. 6 numbers and zip updated.
- [x] Regenerated tables/figures, Chapter 5, abstract, Section 4.1; zip rebuilt.
- [x] Re-rendered the six reports and RESULTS.html into `<run>/html/`
      (`render_reports.R`; originals untouched).
- [x] Thesis restructured (2026-11-25): test sample (old B) is the main evaluation;
      old A is "package scores" (concordance, IBS, AUC); C reduced to one sentence
      citing Hartman 2023 / Li 2025. Brier/calibration version C no longer needed.
- [ ] (If C comes back) Version C vs B gap for Cox in Sc. 4-6 (0.007-0.039) is in-sample Cox
      optimism, not the weights (checked: Cox train vs fresh-sample C differs
      by 0.02-0.03). Consider out-of-sample (cross-fitted) Cox predictions.

## Open from thesis review (2026-11-28)
- [x] (Decided 2026-11-30: use.uno turned off with entry times; see Malka list) Automatic OOB C-index with entry: default use.uno=TRUE uses Uno weights from an
      entry-blind censoring KM (get.uno.weights.train) + LT pair filter. get.cindex(entry=)
      without weights = C^LT (used in sims and the survival::concordance test).
      2026-11-29: user chose option 1 (entry-aware Uno weights), then moved it to the Malka list
      before any code change. NOTE: thesis 3.4.1 (approved) already says the weights use the
      entry-aware G-hat; the code does not do this yet. Implement after Malka, or revise the text.
- [x] AUC base references verified (Crossref) and added to bib: Heagerty, Lumley & Pepe (2000); Uno et al. (2007);
      Hung & Chiang (2010). Package docs cite Heagerty & Zheng (2005).
- [ ] Add a censored zero-entry AUC equality check to tests/entry-time-auc.R (verified by hand
      on pbc, 60% censored: max diff ~5e-15).

- [ ] Read Yao et al. (2022, SMMR, bib yao2022): does it define/justify the entry-conditioned
      Brier weights G(L-)/G(.)? If yes, cite the paper instead of the LTRCforests package in
      thesis 3.4 Brier. (LTRCforests 0.7.0: sbrier_ltrc cites no paper; package has no survival AUC.)
- [ ] Thesis 2.4 Related work: LTRCforests (Yao et al. 2022) = closest prior work: LTRC conditional
      inference forest (partykit) and relative risk forest (bundled randomForestSRC C code, Poisson
      split, not log-rank). Our addition: entry-aware log-rank RSF inside randomForestSRC itself.

## Thesis figures (do at the end of the review)
- [x] Redesigned figures 2026-11-29: MAD and outcome figures -> arrow plots (blind->aware means,
      middle-95% bars); calibration -> expected winner, blind vs aware, faded y=x. Old note: Known issues in mad-boxplots
      (Fig 6.1): unlabeled x ticks (legend only), caption does not say y-scales differ per panel.
      Same for outcome-boxplots and calibration-plot. Generated by
      docs/thesis/generate_review1_results.R.

## Thesis sections removed for now (2026-11-29)
- [ ] 6.6 Summary (with Table tab:metric-reductions, still generated) and 6.7 Historical results
      and reproducibility (TBD) removed from chapters/06-results.tex. Backup of the old text:
      scratchpad 06-results.before-drop-summary.tex. If re-added, consider a sentence on Cox vs RSF
      (Table tab:mad-models).

## Next rerun (after the full external-review pass; 2026-11-30)
Decided 2026-11-30 (user): no design changes for this run. No X-dependent entry scenario, Scenario 1
beta unchanged, truncation 33% only, 100 reps x n = 5,000, small-node problem handled by tuning
nodesize x mtry only (no estimator change). Run folder: simulations/reruns/2026-11-30-review2.
Decided 2026-12-01 (user): option (a). Blind, aware and reference forests each use their own
pilot-tuned settings ("each method at its best"). The thesis must say in one sentence that the
blind-vs-aware forest gains (esp. concordance, now 1.4-3%) mix the effect of entry times and
of the different settings. No same-settings extra run.
One new set of replications with all changes together, then update tables, figures and Ch. 6.
- [ ] Reference arm: Cox and RSF fitted on an untruncated, right-censored sample of the same size
      (external review point 6).
- [ ] Store signed bias mean(S-hat - S) per time point, next to MAD (point 6).
- [ ] Covariate-free baseline (point 7): Kaplan-Meier with delayed entry (and entry-blind KM) as an
      extra row in every table. Ch. 6: one sentence that Cox ranks at chance in Sc. 5-6
      (C error 0.499/0.500, |sum x| effect) and so acts like this baseline.
- [ ] AUC: replace our own entry-aware AUC formula with a published one (user, 2026-11-30).
      Candidates: S. Li (2017, Stat Med, doi:10.1002/sim.7184) and Li et al. (2025, arXiv
      2509.05693v2, built on Li 2017). Both rank by the unconditional S(t|X) and handle truncation
      with weights. NOTE: they target the SOURCE POPULATION, not the entered group, and need the
      entry distribution (pi(t)). Our sim code already has a Li et al. (2025) version (auc_C_curve,
      pi_hat_fun in sim_engine.R; validated in validate_ipw.R). Steps: read Li 2017 in full, check
      its assumptions match ours (C after L, independent truncation), then decide: package
      get.auc.survival and/or the simulation's package-score AUC. Confirm with Malka.
- [ ] Record fit time per arm (blind/aware, Cox/RSF) in every replication; report a small run-time
      table (external review point 16).
- [ ] Zero-entry check as a separate run: 200 replications over the six scenarios (34/34/33x4),
      entry.time = 0 vs no entry argument, Cox and RSF. Script ready (not run):
      simulations/reruns/2026-11-30-zero-entry-check/run_check.R (run with the new package build).
      Then update thesis 6.1: replace the 52-rep and "earlier full run" sentences with this result.
- [ ] "True model" reference row (external review C6): IBS, AUC and concordance of the true survival
      curves on the test sample, i.e. the best achievable score. No extra fits needed.
- [ ] Found 2026-11-30 (engine tests, n = 800, 20 trees): get.brier.survival(entry.time = L) stops
      with "Survival at entry is zero" when an OOB curve has collapsed to 0 before a subject's
      entry (small-node KM collapse, point 5). Real data with small nodes could hit this. Options:
      floor S(L-) / drop such subjects with a warning / fix the node estimator. Decide with point 5.
- [ ] Point 5, KM collapse in small nodes: pending decision (estimator fix exp(-H-bar) / minimum
      at-risk rule / larger nodesize). One-rep check: 10-17% of entry-aware terminal nodes hit S=0
      early (0% blind); exp(-avg NA) cut entry-aware MAD by 7-28% in 5 of 6 scenarios.
      Nodesize test (1 rep, entry-aware RSF): nodesize 6->15->30->50 cut collapsed nodes
      14->8% (Sc. 3) and 17->7% (Sc. 6), and MAD 0.067->0.028 (Sc. 3), 0.079->0.050 (Sc. 6); the
      KM vs exp(-H) gap almost vanishes at 50. Blind forest does not improve. => include nodesize in
      the hyperparameter search before the next rerun (current 6/16 too small for entry-aware).

## Possible later change
- [ ] Entry boundary: maybe switch the package from L <= t to L < t (counting-process
      rule, as survival::coxph). Needs C changes (splitSurv.c, splitUtilSurv.c,
      survival.c, survivalE.c, impute.c), tests, a rerun, and an edit to thesis 2.1
      (approved section: ask first). Decide after discussing with Malka.

## Aligned with Malka (2026-12-02)

- [x] C-index: Hartman et al. (2023), the WEIGHTED version C^IPW2 (Sec. 4.3, Eq. 7; whole
      population), decided 2026-12-02. Added to the package 2026-12-19 (commit cd61e0c):
      get.cindex(..., entry, population = TRUE, window, admin.cutoff); equals the sim
      engine's cindex_C exactly. Sim results already store it (cindex_C_win), no rerun.
- [x] Thesis: split 6.5 into "observed population" (C^LT, Brier) and "whole population"
      (C^IPW2, AUC), with matching 3.4 text. Done 2026-12-19 (approved): two tables
      tab:package-scores-observed / tab:package-scores-population; 3.4 intro, 3.4.1
      (C^IPW eq. + window) and closing paragraph updated. Needs an Overleaf compile check.
- Window (decided 2026-12-19: keep as is for now): our C^IPW2 and AUC use events between
  the 10th and 90th percentiles of observed event times. Hartman's own choice: tau_A = 5th
  percentile of ENTRY times in their simulations (0 in their real data), tau_D "close to
  t_max while keeping weights bounded"; they recommend a sensitivity check over several
  windows. Ours follows the same idea but is narrower. Changing it needs a rerun of fits
  (predictions are not stored). The unweighted C^LT uses all events.
- [ ] Brier score: base it on the LTRCforests implementation (sbrier_ltrc + predictProb).
      Steps: (1) understand what they do; (2) check whether their code is right, and if not,
      why; (3) explain how we plan to improve it.
- [ ] AUC: take it from Li (2017). If any part of our formula comes only from the follow-up
      Li et al. (2025), raise it explicitly, since 2025 is not peer reviewed yet.
- Findings (2026-12-02):
  - Brier (read LTRCforests 0.7.0 sbrier_ltrc.R + predictProb.R; ran sbrier_ltrc on a toy
    example, scratchpad ltrc_brier_check.R): censoring weights G(L)/G(t) from an entry-aware
    reverse KM (prodlim reverse=TRUE with Surv(start,stop,status) matches survfit with entry;
    checked). Predictions are conditioned on entry (1 before L, S(t)/S(L) after). Main issue:
    BS(t) is divided by ALL n, with not-yet-entered subjects adding 0, so BS(t) = (share
    entered by t) x (BS among entered). Toy: t=0.1, 4% entered: 0.002 vs 0.061. Early times
    look good only because few have entered; IBS mixes in the entry pattern. Minor: G(T), G(L),
    S(L) instead of left limits (ties); NA censoring weights filled with the minimum.
    Our version = theirs x n/n_t (average over entered only).
  - AUC: our formula (cases 1/K(T_i), K via Wang + residual-censoring KM, controls unweighted
    at risk) is Li et al. (2025) IPW-2 under Scenario A1. Li 2025 says Li 2016/2017's AUC is
    the KM-based sensitivity with the same unweighted specificity, i.e. NOT the 1/K-weighted
    cases. So the case weighting comes from the 2025 preprint -> raise with Malka. Li 2017
    itself not read (Wiley 403); need library access. Also ours: L_j <= t (paper: L_j < t),
    admin cutoff is our addition, no Lai-Ying small-risk-set adjustment.

## Queued work (decided 2026-12-26, run after the open-items review)
- [ ] Pilot-only check: entry-blind forest with nodesize 1 and 3 (3 pilot samples per scenario,
      same mtry grid). If MAD barely moves, add one sentence with the number in 5.3; if it
      improves noticeably, discuss rerunning the main blind arm.

## Malka meeting feedback (2026-12-30)
- [x] 1. Prefer charts over tables: where a chart and a table show the same thing, move the
      table to a supplementary appendix.
- [x] 2. Make Tables 6.2 (reference) and 6.3 (KM) easier to compare with the other fits.
- [x] 3. Calibration plot: show both entry-aware models in every scenario, not only the better one.
- [x] 4. Report AUC and C (higher is better), not 1-AUC and 1-C, as is standard.
- [x] 5. Simulation AUC "looks almost perfect" and does not match the OOB scores: bug or not?
      Checked 2026-12-30: test AUC is 0.50-0.89; the OOB whole-population AUC matches the test
      AUC within 0.005 for RSF in every scenario (Cox in-sample, up to 0.03 higher). No bug found
      yet. Malka meant the figure: it showed AUC and C as gains, not real values. Done 2026-12-30:
      the figure now shows real AUC and C values (items 1-4 done the same day).

## To discuss with Malka
- [ ] Bias-over-time plot for the entry-aware forest (reviewer point 12): not made. Decided
      2026-12-26 (user): add only if Malka asks. bias_by_time is already saved, so no rerun needed.
- [ ] Fifth arm (entry-blind forest with the entry-aware settings): not run. Decided 2026-12-26
      (user): rely on the pilot check in 5.3 (blind MAD worse at aware settings in all 6
      scenarios); "alone" now said only for Cox. Run it only if Malka asks.
- [ ] Brier/calibration "version C": now dropped with the restructure (test sample is
      the main evaluation; package scores are a correctness check). Confirm she agrees.
- [ ] Cox in-sample scores optimistic in Sc. 4-6 (only matters if version C returns).
- [ ] Final number of replications and sample sizes (her comment #8).
- [ ] Hyperparameter search before the final run (her PDF item #4).
      Node size matters for entry-aware forests (KM collapse in small nodes; nodesize 50 cut
      entry-aware MAD by 40-60% in Sc. 3 and 6 in a one-rep check). Also ask: estimator fix
      (exp(-H-bar) or minimum at-risk rule) instead of / in addition to larger nodes?
- [ ] Real-data example: which dataset, and what is reported there (her comment #10).
- [ ] Framing: entry times fix the curve level (MAD, calibration, Brier); ranking
      (AUC, concordance) barely changes. OK as the main message?
- [ ] Zero-entry check ran in 52 reps of Sc. 1 (plus the earlier 600-rep run and the
      exact match with released 3.9.7). Enough?
- [x] Package Brier score: pooled censoring weights hold only approximately in our DGPs.
      Decided 2026-12-26 (user): do not invent a fix; show IBS as "--" for Sc. 4-5 in Table
      tab:package-scores-observed, with a caption note.
      Reason (external review point 10): C = L + W; with uniform W (Sc. 4-5) the censoring hazard at
      time t depends on time since entry, so one pooled G-hat is wrong. Exponential W (Sc. 1-3) and
      cutoff-only (Sc. 6) are fine. Affects only package Brier/AUC (6.5, Table 6.7). Dropped for now.
- [ ] Entry boundary: the package counts a subject at risk from L (L <= t), following
      the outline; survival::coxph and counting-process theory use L < t. Same results
      with continuous times. Keep L <= t (current choice), or switch to the textbook rule?
      Theory: counting-process framework, where the at-risk process must be
      predictable (left-continuous), giving Y(t) = 1(L < t <= T). See Andersen,
      Borgan, Gill & Keiding (1993), Statistical Models Based on Counting Processes,
      Springer (thesis bib key abgk1993); Fleming & Harrington (1991), Counting
      Processes and Survival Analysis, Wiley.
- [ ] Package Brier/AUC entry-aware formulas (thesis 3.4): no published paper gives the full
      formula. Base = Graf et al. (1999); entry-conditioned censoring weights G(L-)/G(T-),
      G(L-)/G(t) with a delayed-entry reverse KM match LTRCforests::sbrier_ltrc (v0.7.0,
      Yao et al., archived from CRAN 2025-01-10; it cites no paper). Our additions: prediction
      conditioned on S(L-), only subjects with L <= t scored, divided by n_t. Please review.
      External review point 12: C^LT ranks by the unconditional mortality M-hat (covariates only),
      but AUC^LT ranks by q_i(t) = S(t)/S(L_i-), which also depends on entry time: a high-risk case
      who entered just before t gets q ~ 1 and counts as discordant. The standard (Heagerty) AUC
      uses S(t|X), a pure risk ranking; the mixing comes from our conditioning step. Options:
      explain in 3.4.3, or rank AUC by unconditional S(t|X) (code change; Li 2017 / Li et al. 2025
      also use an unconditional score with weights).
- [x] DECIDED 2026-11-30 (user): option (c). Code: R/rfsrc.R and predict turn use.uno off when any
      entry time is positive; man/rfsrc.Rd and tests/entry-time-restored-performance.R updated; all
      entry-time tests pass. Thesis 3.4.1: Uno discussion removed (implementation detail). Tell Malka.
      Original question: Automatic OOB error rate (concordance) with entry times. Current state:
      * Unweighted C-index (use.uno = FALSE, or get.cindex(..., entry = L)): fully correct for left
        truncation. Ranks by the summed cumulative hazard M-hat and compares only pairs where j had
        entered by the time i died. Equals survival::concordance with (start, stop, event).
        Our simulations use this version.
      * Default use.uno = TRUE: the pair rule is still entry-aware (our change), but the Uno weights
        1/G-hat(T_i-)^2 are the original right-censoring weights: G-hat is a censoring KM that counts
        everyone at risk from time 0, ignoring entry. So pairs are correct, weights are not adjusted
        for left truncation.
      * With all entry times zero both versions are unchanged from the original package.
      Supporting left truncation with Uno weights needs one of:
        (a) G-hat with delayed-entry risk sets (same G-hat as our Brier/AUC); simple, partial fix;
        (b) fully conditioned pair weights G(T_i)^2 / (G(L_i) G(L_j)); depends on both subjects, so
            the C code (one weight per subject) would need changing;
        (c) set use.uno = FALSE automatically when entry times are given.
      Which does she prefer? Thesis 3.4.1 (approved) currently describes (a); fix code or text after.
- [ ] AUC novelty claim (thesis 3.4.3, "we know of no published estimator of this form"). Missed
      prior work: S. Li (2017), Stat Med 36(8):1285-1301, doi:10.1002/sim.7184 (bib li2017roc, not
      yet cited), the base of Li et al. (2025). Both estimate the POPULATION AUC with weights
      1/S(L|X); ours scores the entered group with predictions conditioned on entry. Proposal: cite
      Li (2017) next to Li et al. (2025) and replace the claim with one sentence on this difference.
      Text unchanged until Malka agrees.
- [ ] Does entry-aware fitting remove the bias, or only reduce the error? MAD mixes bias and noise.
      Proposal for the next run: (1) reference fit: same models on an UNtruncated, right-censored
      sample of the same size (best achievable error); (2) signed bias mean(S-hat - S) per time.
      Thesis 2.3 softened to "shows how much using entry times reduces the error" (2026-11-30).
- [ ] (User thinking, 2026-11-30) External review point 8: entry-aware Cox has lower calibration error
      than RSF in all scenarios (S2 tie), incl. S4-6 where RSF wins MAD; the decile calibration
      error rewards near-constant predictions at the right level. Proposed: 2 sentences in 6.3 and
      1 in 4.6 (both locked). No change yet.
- [ ] Entry depending on covariates (external review point 9): in all six DGPs L is independent
      of X, so ignoring entry mostly shifts the curve level and ranking barely changes. Assumption 1
      (T indep. L | X) allows L to depend on X (realistic: age, diagnosis timing); then the blind
      fit gets covariate effects wrong and ranking should change too. Add one scenario with
      X-dependent entry? Affects the main message "entry fixes level, not ranking".
- [ ] Scenario 1 has almost no covariate signal (external review point 15): beta = +-0.1, true Cox
      concordance ~0.57, so the forest mostly fits noise and S1 mainly tests the overall curve.
      Scenario 3 (C ~0.70) supports "Cox wins when correctly specified". Options: one sentence in
      5.2/6.2, and/or stronger effects (e.g. beta = +-0.5) in the next rerun. S1 comes from the
      project outline: keep as is?
- [ ] (Dropped for now, 2026-11-30) External review point 18: 3.3 does not say how to score new data
      with entry times (predict() takes no test entry; pass entry.time to the get.* score
      functions) or why entry.time= instead of Surv(start, stop, event). VIMP, na.impute, partial,
      subsample already handle entry and have tests.
- [ ] Unwritten sections: Position within existing work, Discussion, Appendix.
- [ ] (2026-12-01) Tell Malka: in the review-2 run the entry-blind and entry-aware forests use
      DIFFERENT settings, each tuned separately in the pilot (blind nodesize 6 everywhere; aware
      15-120). So forest gains blind -> aware mix the effect of entry times and of the settings
      (thesis 5.3 says this). Concordance gain rose to 1.4-3% partly for this reason. Ask: OK, or
      also report a same-settings comparison (~2-3 h extra run)?
      (2026-12-02) Answered from the pilot, no extra run: blind forest at the AWARE settings
      has MAD 0.002-0.015 worse than at its own settings in all 6 scenarios (3 pilot reps,
      same training samples), so with identical settings the MAD reduction is 1.2-3.4 pp
      LARGER (e.g. Sc1 77% -> 79%, Sc6 65% -> 69%). Reported gains are slightly conservative.
      Added two sentences to thesis 5.3.

- [ ] (2026-12-02) Which group should the package scores describe? Checked Hartman et al. (2023)
      (author manuscript, PMC9931496). The package C-index with entry is their C^LT (Sec. 3.2,
      Eq. 4): pairs with A_j <= T_i, no weights; the paper says survival::concordance implements
      it. It describes the people we could observe (both entered by T_i), so it depends on the
      entry pattern; in their simulations it underestimated the population C. Their proposal
      C^IPW2 (Eq. 7) weights each pair by 1/K(T_i)^2, K(t) = P(entered by t and not censored at
      t), estimated with Wang (1991) weights and the residual-censoring KM, i.e. the same pi(t)
      as our Li et al. AUC. Without weights = observed people; with entry+censoring weights =
      whole population (censoring weights alone, like Uno, would not fix truncation).
      Current package:
        C-index  observed people: yes (C^LT, Hartman) | population: no, published (C^IPW2)
        Brier    observed people: yes (ours; censoring weights as LTRCforests) | population: no, no paper
        AUC      observed people: no, no paper         | population: yes (Li 2017 / Li et al. 2025)
      Ask Malka: should all three target the same group, and which one? If population, adding
      C^IPW2 is small (pi(t) already in the package); Brier would need our own formula.

## Later (decide after the above)

- [ ] Hyperparameter search before a larger experiment (PDF #4).
- [ ] Final number of replications and sample sizes (Comments #8).
- [ ] Real-data analysis (Comments #10): find a left-truncated dataset.

## Closed

- [x] Competing risks: dropped for now (PDF #1, Comments #9).
- [x] Each replication draws new training and test data (Comments #7):
      already true, `sim_engine.R:322-338`.

- [ ] (2026-12-25) Upstream bug, not ours: get.rmst() in R/utilities_survival.R (~line 198) has the OOB check reversed: it uses in-bag survival when OOB exists. Comment says "use OOB values if available". Consider reporting upstream.
