Hi, following our meeting today, here's a summary of where we landed, with a concrete
example to show the correction I meant.

**Example.** Say 100 people have a disease: 30 are very sick and 70 are mildly sick. 27 of
the very sick die before they could enter the study, so the study sees only 3 very sick
and 70 mildly sick people. In real data, we don't know the 27 exist. Suppose our LTRC
forest, trained on these 73, is very good at separating very sick from mildly sick people,
but not good at ranking within the mildly sick group.

**Two things we could measure:**

1. **Observed population:** how good the model is on the 73 people in the study. Most
   pairs are mild vs mild, so the C-index is low (say 0.65).
2. **Whole population:** how good the model is on all 100 people. Many pairs are very sick
   vs mild, so the C-index is higher (say 0.85).

**When each one is useful:**

- **Observed population:** when the model will be used on the same kind of people as in
  the study, i.e. people who also arrive late (e.g. patients who reach a specialist clinic
  some time after diagnosis). It answers: "how well will the model do on the patients I
  will actually see?" The answer depends on the entry pattern of the study, so it is hard
  to compare across studies.
- **Whole population:** when the model is meant for everyone from time zero (e.g. all
  patients at diagnosis), or when we want to compare models or studies with different
  entry patterns. It answers: "how good is the model in itself?" It needs the weights, so
  it is noisier when few people entered early.

## What we plan to take (agreed with Malka, 2026-12-02)

### Observed population

| Score | What we take | Source | Status in our work |
|---|---|---|---|
| C-index | C^LT: entry-restricted pairs, no weights | Hartman et al. (2023), Eq. 4 | ✓ done (matches `survival::concordance`) |
| Brier | LTRCforests formula, improved: average over entered subjects only; left limits for ties | LTRCforests `sbrier_ltrc` (no paper) | ✓ Done\* |
| AUC | — | no paper found | ✗ not planned |

\* **Brier: what we changed from LTRCforests.** LTRCforests is mostly correct: its
censoring weights G(L)/G(t) use entry times (we checked them against `survival::survfit`),
and it conditions each prediction on survival to entry, S(t)/S(L). The one issue: it
averages over all subjects, including those who have not entered yet, who add 0 error. So
its score equals (share entered by t) × (the real error among those in the study), and
early times look too good for any model (in a test example, at a time when 4% had entered:
0.002 instead of 0.061). The integrated score then depends on the entry pattern. We
changed:

1. Average only over the subjects who had entered by t.
2. Use the values just before T and L for ties (they use the values at T and L).
3. Built into randomForestSRC, including OOB predictions. With no entry times it equals
   the package's original Brier score.

The two formulas side by side. Subject $i$ entered at $L_i$, has observed time $T_i$ and
event indicator $\delta_i$; $\hat G$ is the entry-aware censoring curve. Differences are
marked in red.

**LTRCforests:**

$$
\mathrm{BS}^{\mathrm{LTRCforests}}(t)=\frac{1}{\color{red}{n}}\sum_{i=1}^{n}
\mathbb{1}(L_i\le t)\left[\delta_i\,\mathbb{1}(T_i\le t)\,q_i(t)^2\,
\frac{\hat G(L_i)}{\hat G(T_i)}
+\mathbb{1}(T_i>t)\,\{1-q_i(t)\}^2\,\frac{\hat G(L_i)}{\hat G(t)}\right],
\qquad q_i(t)=\frac{\hat S(t\mid x_i)}{\hat S(L_i\mid x_i)}
$$

**Ours:**

$$
\mathrm{BS}^{\mathrm{ours}}(t)=\frac{1}{\color{red}{n_t}}\sum_{i=1}^{n}
\mathbb{1}(L_i\le t)\left[\delta_i\,\mathbb{1}(T_i\le t)\,q_i(t)^2\,
\frac{\hat G(L_i^{\color{red}{-}})}{\hat G(T_i^{\color{red}{-}})}
+\mathbb{1}(T_i>t)\,\{1-q_i(t)\}^2\,\frac{\hat G(L_i^{\color{red}{-}})}{\hat G(t)}\right],
\qquad q_i(t)=\frac{\hat S(t\mid x_i)}{\hat S(L_i^{\color{red}{-}}\mid x_i)}
$$

where $n_t=\#\{i: L_i\le t\}$ is the number of subjects who had entered by $t$, and
$L_i^-$, $T_i^-$ mean "just before" $L_i$, $T_i$. The bracket is the same in both. In
LTRCforests a subject who has not entered yet has prediction 1 and is alive, so their
bracket is 0, which is what $\mathbb{1}(L_i\le t)$ writes out. Without ties,

$$
\mathrm{BS}^{\mathrm{ours}}(t)=\frac{n}{n_t}\,\mathrm{BS}^{\mathrm{LTRCforests}}(t).
$$

### Whole population

| Score | What we take | Source | Status in our work |
|---|---|---|---|
| C-index | C^IPW2: C^LT pairs weighted by 1/π(T_i)² | Hartman et al. (2023), Eq. 7 | ✓ Done (`get.cindex(..., population = TRUE)`; events between the 10th and 90th percentiles of event times) |
| Brier | — | no paper found | ✗ not planned |
| AUC | Cases weighted 1/π(T_i), controls unweighted | Li (2017); case weighting may come only from Li et al. (2025), not peer reviewed: to check in Li (2017) and raise with Malka | ✓ done |

## Full details: what each R package measures today

RC = right censoring, LT = left truncation, LTRC = both.

### Table 1: Observed population (no weights; adjust the risk sets only)

| R package | Score | RC only (no weights) | LTRC: existing work | LTRC: ours |
|---|---|---|---|---|
| randomForestSRC (CRAN) | C-index | ✓ Harrell (`use.uno = FALSE`) | ✗ | ✓ C^LT (Hartman 2023, Eq. 4) |
| randomForestSRC (CRAN) | Brier | — (only with weights, see Table 2) | ✗ | ✓ LTRCforests formula, improved\* |
| randomForestSRC (CRAN) | AUC | — (only with weights, see Table 2) | ✗ | ✗ |
| survival (`concordance`) | C-index | ✓ Harrell | ✓ C^LT (Hartman 2023) | |
| LTRCforests | Brier | — | ✓ Done\* (see the Brier note above) | |

### Table 2: Whole population (adjust the risk sets and add weights)

| R package | Score | RC only (censoring weights) | LTRC: existing work (entry + censoring weights) | LTRC: ours |
|---|---|---|---|---|
| randomForestSRC (CRAN) | C-index | ✓ Uno (`use.uno = TRUE`, default) | ✗ | ✓ C^IPW2 (Hartman 2023, Eq. 7) |
| randomForestSRC (CRAN) | Brier | ✓ Graf | ✗ | ✗ (no paper found) |
| randomForestSRC (CRAN) | AUC | ✓ Uno / Hung–Chiang | ✗ | ✓ Li et al. |
| survival (`concordance`) | C-index | ✓ `timewt` options (Uno-type)\*\* | ✗ (not that we know) | |
| LTRCforests | Brier | ✓ Graf (when all entries are 0)\*\* | ✗ | |

"—" means the version does not exist: the Brier score and AUC always need censoring
weights, so they have no unweighted (Table 1) version under RC. randomForestSRC does
support both under RC, with weights (Table 2).
\* See the Brier note above.
\*\* Not yet verified.

## References

- Hartman, N., Kim, S., He, K., Kalbfleisch, J. D. (2023). Concordance indices with
  left-truncated and right-censored data. *Biometrics* 79(3), 1624–1634.
  C^LT: Sec. 3.2, Eq. 4. C^IPW2: Sec. 4.3, Eq. 7.
- Li, S. (2017). Estimating time-dependent ROC curves using data under prevalent
  sampling. *Statistics in Medicine* 36(8), 1285–1301.
- Li, K. et al. (2025). Cumulative/Dynamic Time-Dependent ROC Analysis for
  Left-Truncated and Right-Censored Data. arXiv:2509.05693 (not peer reviewed).
- Graf, E. et al. (1999). Assessment and comparison of prognostic classification
  schemes for survival data. *Statistics in Medicine* 18, 2529–2545.
- Uno, H. et al. (2007). Evaluating prediction rules for t-year survivors with
  censored regression models. *JASA* 102, 527–537.
- LTRCforests R package v0.7.0 (Yao, Frydman, Larocque, Simonoff), `sbrier_ltrc`.
