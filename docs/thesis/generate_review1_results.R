## Tables and figures for the review-1 revision of the thesis.
## From the repository root:
##   Rscript docs/thesis/generate_review1_results.R [run-directory] [--partial]
## Reads saved results only; never fits models. --partial builds results
## from whatever checkpoints exist (for testing the layout only).
args <- commandArgs(trailingOnly = TRUE)
partial <- "--partial" %in% args
args <- setdiff(args, "--partial")
run <- if (length(args)) args[1] else "simulations/reruns/2026-11-25-review1"
dest <- Sys.getenv("REVIEW1_DEST", "docs/thesis/overleaf/review-1-revision")
dir.create(file.path(dest, "tables"), showWarnings = FALSE)
dir.create(file.path(dest, "figures"), showWarnings = FALSE)

folders <- sort(basename(dirname(Sys.glob(file.path(run, "source", "0*", "setup.rds")))))
stopifnot(length(folders) == 6L)
provenance <- readRDS(file.path(run, "package-provenance.rds"))
load_result <- function(folder) {
  path <- file.path(run, "results", folder, "results_phases.rds")
  if (file.exists(path)) {
    r <- readRDS(path)
    stopifnot(identical(r$package_provenance, provenance))
    return(r)
  }
  if (!partial) stop("missing ", path)
  source(file.path(run, "source/_common/sim_engine.R"))
  cps <- Sys.glob(file.path(run, "checkpoints", folder, "rep-*.rds"))
  if (length(cps) < 2) return(NULL)
  res <- lapply(cps, function(p) readRDS(p)$result)
  setup <- readRDS(file.path(run, "source", folder, "setup.rds"))
  combine_replications(res, setup, list(name = folder), list(label = "MAD"),
                       res[[1]]$settings[["m_test"]], res[[1]]$settings[["t_star"]],
                       provenance)
}
results <- lapply(folders, load_result)
names(results) <- folders
available <- which(!vapply(results, is.null, logical(1)))
n_rep_by <- vapply(results[available], `[[`, numeric(1), "n_rep")
n_rep <- unique(n_rep_by)
if (!partial) stopifnot(length(available) == 6L)
## The zero-entry check ran only in the replications that requested it (NA elsewhere).
for (r in results[available]) {
  stopifnot(all(r$noop$rsf == 0, na.rm = TRUE), all(r$noop$cox < 1e-8, na.rm = TRUE))
}
## "100 for Scenarios 1--3, 20 for Scenario 4 and 12 for Scenarios 5--6"
reps_text <- local({
  runs <- rle(as.integer(n_rep_by)); ends <- cumsum(runs$lengths); starts <- ends - runs$lengths + 1
  sc <- available
  parts <- sprintf("%d for Scenario%s %s", runs$values, ifelse(runs$lengths > 1, "s", ""),
                   ifelse(runs$lengths > 1, paste0(sc[starts], "--", sc[ends]), sc[starts]))
  if (length(parts) == 1) sprintf("%d for every scenario", runs$values)
  else paste(paste(head(parts, -1), collapse = ", "), "and", tail(parts, 1))
})

line <- function(cells) paste0(paste(cells, collapse = " & "), " \\\\")
num <- function(x, d) formatC(x, format = "f", digits = d)
pct <- function(x) paste0(num(x, 1), "\\%")

## Concordance and AUC are stored as errors (1 - C, 1 - AUC) but reported as
## C and AUC, where higher is better.
higher_better <- function(field) grepl("^(cindex|auc)", field)
as_score <- function(x, field) if (higher_better(field)) 1 - x else x

## Paired statistics for one family on one result field. The gain is the
## improvement from entry times: the drop in an error, or the rise in C or AUC,
## so positive values always favor entry-aware fitting. Reduction (percent of
## the entry-blind error) is given for errors only.
stats <- function(r, field, family) {
  e0 <- as_score(r[[field]][[paste0("p1_", family, "_lt")]], field)
  eL <- as_score(r[[field]][[paste0("p2_", family, "_lt")]], field)
  stopifnot(all(is.finite(c(e0, eL))))
  dd <- if (higher_better(field)) eL - e0 else e0 - eL
  c(blind = mean(e0), aware = mean(eL), gain = mean(dd),
    mcse = sd(dd) / sqrt(length(dd)),
    reduction = if (higher_better(field)) NA else 100 * mean(dd) / mean(e0),
    improved = sum(dd > 0), n = length(dd))
}
gain_cell <- function(s, d) paste0(num(s[["gain"]], d), " (", num(s[["mcse"]], d), ")")

## Table helpers. Bold marks the better of two values (signed bias: closer to
## 0); if both round to the same number, neither is bold. Scenarios are
## separated by a rule and numbered on their first row only.
fmt <- function(x, d) sub("^-(0\\.0+)$", "\\1", num(x, d))   # no "-0.000"
bf <- function(x, on) if (on) paste0("\\textbf{", x, "}") else x
better <- function(a, b, field) {
  if (field == "bias") abs(a) < abs(b) else if (higher_better(field)) a > b else a < b
}
pair_bold <- function(a, b, field, d) {
  sa <- fmt(a, d); sb <- fmt(b, d)
  if (sa == sb) return(c(sa, sb))
  c(bf(sa, better(a, b, field)), bf(sb, better(b, a, field)))
}
## Blind vs aware: bold only when the paired gain exceeds two Monte Carlo
## standard errors, so noise-level differences are not marked.
ba_bold <- function(s, field, d) {
  if (abs(s[["gain"]]) <= 2 * s[["mcse"]]) return(c(fmt(s[["blind"]], d), fmt(s[["aware"]], d)))
  pair_bold(s[["blind"]], s[["aware"]], field, d)
}
scenario_rows <- function(groups) {
  out <- character(0)
  for (j in seq_along(groups)) {
    if (j > 1) out <- c(out, "\\midrule")
    for (k in seq_along(groups[[j]])) {
      cells <- groups[[j]][[k]]; if (k > 1) cells[1] <- ""
      out <- c(out, line(cells))
    }
  }
  out
}
BOLD_BA <- paste("Bold: the better of the entry-blind and entry-aware fits, where the gain",
                 "exceeds two Monte Carlo standard errors.")

## pos "H" (float package) keeps a results table where it is in the text.
table_env <- function(colspec, header, rows, caption, label, size = "\\small",
                      header2 = NULL, pos = "H") {
  c("% Generated by docs/thesis/generate_review1_results.R; do not edit by hand.",
    paste0("\\begin{table}[", pos, "]"), paste0("\\centering", size), "\\setlength{\\tabcolsep}{4pt}",
    paste0("\\begin{tabular}{", colspec, "}"), "\\toprule", header2, line(header),
    "\\midrule", rows, "\\bottomrule", "\\end{tabular}",
    paste0("\\caption{", caption, "}"), paste0("\\label{", label, "}"), "\\end{table}")
}
COMMON <- paste("Gain is the mean paired improvement from using entry times: the drop in an error,",
                "or the rise in $C$ or AUC; positive values favor entry-aware fitting. Monte Carlo",
                "standard errors in parentheses. Replications: \\SimReplicationsText{}.")

## ---- MAD ----
rows <- scenario_rows(lapply(available, function(i) lapply(c("cox", "rsf"), function(f) {
  s <- stats(results[[i]], "overall", f)
  c(i, if (f == "cox") "Cox" else "RSF", ba_bold(s, "overall", 4),
    gain_cell(s, 4), pct(s[["reduction"]]))
})))
writeLines(table_env("clrrrr", c("Scenario", "Model", "Entry-blind", "Entry-aware",
                                 "Gain (MCSE)", "Reduction"), rows,
  paste("Mean absolute survival-curve error (MAD) on the test covariates.", COMMON,
        "Reduction is the gain divided by the mean entry-blind error.", BOLD_BA), "tab:mad"),
  file.path(dest, "tables", "mad-results.tex"))

## ---- entry-aware Cox vs RSF (MAD) ----
## Expected winner from the scenario design (Table tab:dgp): Cox when its linear
## PH form is correct (Scenarios 1 and 3), RSF otherwise.
SPEC <- c("Yes (Weibull PH)", "No (non-PH, nonlinear)", "Yes (exponential PH)",
          "No (nonlinear effect)", "No (non-PH, V-shaped)", "No (non-PH, V-shaped)")
EXPECT <- c("Cox", "RSF", "Cox", "RSF", "RSF", "RSF")
rows <- unlist(lapply(available, function(i) {
  o <- results[[i]]$overall
  cox <- o$p2_cox_lt; rsf <- o$p2_rsf_lt
  stopifnot(all(is.finite(c(cox, rsf))))
  dd <- cox - rsf
  line(c(i, SPEC[i], EXPECT[i], num(mean(cox), 4), num(mean(rsf), 4),
         paste0(num(mean(dd), 4), " (", num(sd(dd) / sqrt(length(dd)), 4), ")"),
         paste0(sum(dd > 0), "/", length(dd)), if (mean(dd) > 0) "RSF" else "Cox"))
}))
writeLines(table_env("cllrrrrl", c("Scenario", "Cox correctly specified?", "Expected",
                                   "Cox", "RSF", "Cox $-$ RSF (MCSE)", "RSF better", "Winner"), rows,
  paste("Mean absolute survival-curve error (MAD) of the two entry-aware fits.",
        "``Cox $-$ RSF'' is the mean paired difference; positive values favor the forest.",
        "Monte Carlo standard errors in parentheses. ``RSF better'' counts the replications",
        "in which the forest had the lower MAD."), "tab:mad-models", size = "\\footnotesize"),
  file.path(dest, "tables", "mad-models.tex"))

## ---- versioned outcome metrics ----
## Each version shows the mean entry-aware error and the gain (MCSE).
## 'omit' names fields and the scenarios where they are shown as "--".
versioned_table <- function(fields, version_names, file, caption, label, d = 4, omit = list()) {
  d <- setNames(rep_len(d, length(fields)), fields)   # gain digits per field
  rows <- scenario_rows(lapply(available, function(i) {
    st <- lapply(c(cox = "cox", rsf = "rsf"), function(f) lapply(setNames(fields, fields),
      function(fl) if (i %in% omit[[fl]]) NULL else stats(results[[i]], fl, f)))
    lapply(c("cox", "rsf"), function(f) {
      o <- if (f == "cox") "rsf" else "cox"
      cells <- unlist(lapply(fields, function(fl) {
        s <- st[[f]][[fl]]
        if (is.null(s)) return(c("--", "--"))
        c(pair_bold(s[["aware"]], st[[o]][[fl]][["aware"]], fl, 4)[1], gain_cell(s, d[[fl]]))
      }))
      c(i, if (f == "cox") "Cox" else "RSF", cells)
    })
  }))
  k <- length(fields)
  header2 <- c(line(c("", "", paste0("\\multicolumn{2}{c}{", version_names, "}"))),
               paste(vapply(seq_len(k), function(j)
                 sprintf("\\cmidrule(lr){%d-%d}", 2 * j + 1, 2 * j + 2), ""), collapse = ""))
  header <- c("Scenario", "Model", rep(c("Mean", "Gain (MCSE)"), k))
  writeLines(table_env(paste0("cl", strrep("rr", k)), header, rows,
                       paste(caption, COMMON, "Bold: the better mean of Cox and RSF."), label,
                       size = "\\footnotesize",
                       header2 = header2),
             file.path(dest, "tables", file))
}
## Main results: untruncated test sample.
## Errors get a Reduction column (percent of the entry-blind error); C and AUC
## do not, since a percent change of a score near 0.5-0.9 is not meaningful.
simple_table <- function(field, file, caption, label, d = 4, gd = d + 1) {
  hb <- higher_better(field)
  rows <- scenario_rows(lapply(available, function(i) lapply(c("cox", "rsf"), function(f) {
    s <- stats(results[[i]], field, f)
    c(i, if (f == "cox") "Cox" else "RSF", ba_bold(s, field, d),
      gain_cell(s, gd), if (!hb) pct(s[["reduction"]]))
  })))
  writeLines(table_env(if (hb) "clrrr" else "clrrrr",
                       c("Scenario", "Model", "Entry-blind", "Entry-aware", "Gain (MCSE)",
                         if (!hb) "Reduction"), rows,
                       paste(c(caption, COMMON,
                               if (!hb) "Reduction is the gain divided by the mean entry-blind error.",
                               BOLD_BA),
                             collapse = " "),
                       label),
             file.path(dest, "tables", file))
}
simple_table("cindex_B", "concordance-results.tex",
  "Concordance $C$ on the test sample, with the mortality risk score (higher is better).",
  "tab:concordance")
simple_table("brier_B", "brier-results.tex",
  "Integrated Brier score (IBS) on the test sample (lower is better). The integration horizon differs between scenarios.",
  "tab:brier", d = 3)
simple_table("auc_B", "auc-results.tex",
  "Time-averaged AUC $\\overline{\\mathrm{AUC}}$ on the test sample (higher is better).",
  "tab:auc")
simple_table("calib_B", "calibration-results.tex",
  "Calibration error $\\mathrm{CE}(t^*)$ on the test sample (lower is better), with ten groups, at the population median event time $t^*$.",
  "tab:calibration", gd = 4)

## Package check: entry-aware scores on the truncated training data.
versioned_table(c("cindex", "brier"), c("Concordance $C$", "IBS"),
  "package-scores-observed.tex",
  paste("Entry-aware scores that describe the observed subjects, computed on the truncated training data",
        "(Section~\\ref{sec:package-scores}): OOB for RSF, in-sample for Cox. Mean is the mean score",
        "over replications; higher is better for $C$, lower for the IBS.",
        "Concordance is unweighted and uses all events. The Brier censoring weights assume that the",
        "chance of being censored depends only on the time $t$, not on the time since entry. This fails",
        "in Scenarios 4 and 5, where the follow-up length is uniform, so their IBS is not shown."),
  "tab:package-scores-observed", d = c(5, 4), omit = list(brier = 4:5))
versioned_table(c("cindex_C_win", "auc_C_win"), c("Concordance $C$", "AUC"),
  "package-scores-population.tex",
  paste("Entry-aware scores that describe the whole population, computed on the truncated training data",
        "(Section~\\ref{sec:package-scores}): OOB for RSF, in-sample for Cox. Mean is the mean score",
        "over replications; higher is better.",
        "Concordance is weighted as in Hartman et al.\\ and the AUC as in Li et al.; both use the times",
        "between the 10th and 90th percentiles of the observed event times."),
  "tab:package-scores-population", d = c(5, 5))
unlink(file.path(dest, "tables", "package-scores.tex"))
unlink(file.path(dest, "tables", "ipw-check.tex"))

## ---- percentage reductions (MAD and version B) ----
red_fields <- c(overall = "MAD", brier_B = "IBS", calib_B = "Calibration")
rows <- vapply(available, function(i) line(c(i, unlist(lapply(names(red_fields), function(fl)
  vapply(c("cox", "rsf"), function(f) pct(stats(results[[i]], fl, f)[["reduction"]]), ""))))),
  character(1))
writeLines(table_env(paste0("c", strrep("rr", length(red_fields))),
  c("Scenario", rep(c("Cox", "RSF"), length(red_fields))), rows,
  paste("Percentage reduction in mean error after supplying entry times,",
        "$100(\\overline E^{0}-\\overline E^{\\mathrm{LT}})/\\overline E^{0}$.",
        "MAD uses the true curves; the other metrics use the test sample."),
  "tab:metric-reductions", size = "\\footnotesize",
  header2 = c(line(c("", paste0("\\multicolumn{2}{c}{", red_fields, "}"))),
              paste(sprintf("\\cmidrule(lr){%d-%d}", 2 * seq_along(red_fields),
                            2 * seq_along(red_fields) + 1), collapse = ""))),
  file.path(dest, "tables", "metric-reductions.tex"))

## ---- run info and hyperparameters ----
setups <- lapply(folders, function(f) readRDS(file.path(run, "source", f, "setup.rds")))
m_test <- unique(vapply(results[available], function(r) as.numeric(r$m_test), 0))
writeLines(c("% Generated run metadata.",
  sprintf("\\newcommand{\\SimReplications}{%d}", as.integer(max(n_rep))),
  sprintf("\\newcommand{\\SimReplicationsText}{%s}", reps_text),
  sprintf("\\newcommand{\\SimTotalReplications}{%d}", as.integer(sum(n_rep_by))),
  sprintf("\\newcommand{\\SimTrainN}{%s}", formatC(setups[[1]]$ltrc$n_ltrc, big.mark = ",", format = "d")),
  sprintf("\\newcommand{\\SimTrees}{%d}", setups[[1]]$rsf_hp$ntree),
  sprintf("\\newcommand{\\SimTestN}{%s}", formatC(m_test, big.mark = ",", format = "d")),
  sprintf("\\newcommand{\\RunCommit}{\\texttt{%s}}",
          readLines(file.path(run, "package_commit.txt"))[1])),
  file.path(dest, "tables", "run-info.tex"))
rows <- vapply(seq_along(setups), function(i)
  line(c(i, setups[[i]]$rsf_hp$mtry, setups[[i]]$rsf_hp$nodesize,
         if (!is.null(results[[i]])) results[[i]]$n_rep else "--")), character(1))
writeLines(table_env("crrr", c("Scenario", "mtry", "nodesize", "Replications"), rows,
  "Forest settings. Every scenario uses \\SimTrees{} trees and \\SimTrainN{} training subjects per replication.",
  "tab:hyperparameters", size = ""), file.path(dest, "tables", "hyperparameters.tex"))

## ---- review 2: per-fit settings, reference fits, KM baselines, true model, run time ----
review2 <- all(vapply(results[available], function(r) !is.null(r$extra), TRUE))
if (review2) {
  num0 <- function(x, d) sub("^-(0\\.0+)$", "\\1", num(x, d))   # no "-0.0000"
  hp_cell <- function(h) as.integer(c(h[["nodesize"]], h[["mtry"]]))
  rows <- vapply(available, function(i) { h <- results[[i]]$hp_used
    line(c(i, hp_cell(h["blind", ]), hp_cell(h["aware", ]), hp_cell(h["ref", ]), results[[i]]$n_rep)) },
    character(1))
  writeLines(table_env("cccccccr", c("Scenario", rep(c("nodesize", "mtry"), 3), "Replications"),
    rows, paste("Forest settings, chosen separately for each fit in a pilot",
                "of three replications by the lowest mean MAD. Every forest uses \\SimTrees{} trees and",
                "\\SimTrainN{} training subjects per replication."),
    "tab:hyperparameters", size = "", pos = "htbp",
    header2 = c(line(c("", "\\multicolumn{2}{c}{Entry-blind}", "\\multicolumn{2}{c}{Entry-aware}",
                       "\\multicolumn{2}{c}{Reference}", "")),
                "\\cmidrule(lr){2-3}\\cmidrule(lr){4-5}\\cmidrule(lr){6-7}")),
    file.path(dest, "tables", "hyperparameters.tex"))

  ## One table to compare every fit: Kaplan--Meier (no covariates), Cox and
  ## RSF, entry-blind, entry-aware and reference (untruncated sample; none for
  ## KM). Two blocks: MAD, then signed bias.
  xmean <- function(r, k, f) mean(r$extra[[k]][[f]])
  fit_row <- function(r, f) {
    m <- function(k) if (k %in% names(r[[f]])) mean(r[[f]][[k]]) else xmean(r, k, f)
    c(m("km_blind"), m("km_aware"), m("p1_cox_lt"), m("p2_cox_lt"), m("ref_cox"),
      m("p1_rsf_lt"), m("p2_rsf_lt"), m("ref_rsf"))
  }
  block <- function(f, title) c(paste0("\\multicolumn{9}{l}{\\emph{", title, "}}\\\\"),
    vapply(available, function(i) { v <- fit_row(results[[i]], f)
      line(c(i, pair_bold(v[1], v[2], f, 3), pair_bold(v[3], v[4], f, 3), fmt(v[5], 3),
             pair_bold(v[6], v[7], f, 3), fmt(v[8], 3))) }, character(1)))
  REF_COL <- ">{\\columncolor{gray!14}}r"
  header2 <- c(line(c("", "\\multicolumn{2}{c}{Kaplan--Meier}", "\\multicolumn{3}{c}{Cox}",
                      "\\multicolumn{3}{c}{RSF}")),
               "\\cmidrule(lr){2-3}\\cmidrule(lr){4-6}\\cmidrule(lr){7-9}")
  writeLines(table_env(paste0("crrrr", REF_COL, "rr", REF_COL), c("Scenario", "Blind", "Aware", "Blind", "Aware", "Ref.",
                                      "Blind", "Aware", "Ref."),
    c(block("overall", "MAD (lower is better)"), "\\midrule",
      block("bias", "Signed bias (near 0 is better; positive: predicted survival too high)")),
    paste("Mean survival-curve error (MAD) and signed bias, the mean of $\\widehat S-S$ over test",
          "subjects and grid times, for every fit. Kaplan--Meier uses no covariates and gives the same",
          "curve for every subject. Ref.\\ (reference): the same model fitted on an untruncated sample of",
          "the same size with entry at zero and the same censoring rule (shaded).",
          "Bold: the better of the entry-blind and entry-aware fits of each model.",
          "Replications: \\SimReplicationsText{}."),
    "tab:reference", size = "\\footnotesize", header2 = header2),
    file.path(dest, "tables", "reference-results.tex"))
  unlink(file.path(dest, "tables", "km-results.tex"))

  ## Best achievable scores: the true survival curves, next to the entry-aware fits.
  TM_FIELDS <- c("brier_B", "auc_B", "cindex_B", "calib_B")
  grey <- function(x) paste0("\\textcolor{gray}{", x, "}")
  rows <- scenario_rows(lapply(available, function(i) { r <- results[[i]]
    g <- function(m, f) as_score(if (m == "truth") xmean(r, "truth", f)
                                 else mean(r[[f]][[paste0("p2_", m, "_lt")]]), f)
    fits <- vapply(TM_FIELDS, function(f) pair_bold(g("cox", f), g("rsf", f), f, 3), character(2))
    list(c(i, grey("True model"), grey(vapply(TM_FIELDS, function(f) fmt(g("truth", f), 3), ""))),
         c(i, "Cox (aware)", fits[1, ]), c(i, "RSF (aware)", fits[2, ]))
  }))
  writeLines(table_env("clrrrr", c("Scenario", "Predictions", "IBS", "AUC", "Concordance $C$",
                                   "Calibration error"), rows,
    paste("Test-sample scores of the true survival curves and of the entry-aware fits. Lower is better",
          "for the IBS and the calibration error, higher for AUC and $C$. The true curves give the best IBS,",
          "AUC and calibration in every scenario; for concordance, see the text. Grey: the true model,",
          "the benchmark. Bold: the better of the two fits.",
          "Replications: \\SimReplicationsText{}."),
    "tab:true-model", size = "\\footnotesize"), file.path(dest, "tables", "true-model.tex"))

  ## Fit time per forest (seconds, mean over replications).
  rows <- vapply(available, function(i) { ft <- results[[i]]$fit_seconds
    line(c(i, num0(c(mean(ft$rsf_blind), mean(ft$rsf_aware), mean(ft$cox_blind), mean(ft$cox_aware)), 2))) },
    character(1))
  writeLines(table_env("crrrr", c("Scenario", "RSF blind", "RSF aware", "Cox blind", "Cox aware"), rows,
    paste("Mean fit time in seconds on one core (\\SimTrainN{} subjects, \\SimTrees{} trees).",
          "Forest times also reflect the different settings of Table~\\ref{tab:hyperparameters}."),
    "tab:runtime", size = ""), file.path(dest, "tables", "runtime.tex"))
}

## ---- figures: actual errors, entry-blind vs entry-aware ----
COL <- c("#9ecae1", "#08519c", "#fdae6b", "#a63603")
ARMS <- c("p1_cox_lt", "p2_cox_lt", "p1_rsf_lt", "p2_rsf_lt")
LAB <- c("Cox blind", "Cox aware", "RSF blind", "RSF aware")
boxpanel <- function(r, field, main) {
  v <- lapply(ARMS, function(a) r[[field]][[a]])
  boxplot(v, col = COL, names = rep("", 4), main = main, las = 1, outline = FALSE,
          cex.axis = 0.8, cex.main = 0.95)
}
box_figure <- function(fields, row_labels, file) {
  png(file.path(dest, "figures", file), width = 2400, height = 520 * length(fields) + 160, res = 220)
  layout(rbind(matrix(seq_len(6 * length(fields)), nrow = length(fields), byrow = TRUE),
               6 * length(fields) + 1), heights = c(rep(1, length(fields)), 0.25))
  par(mar = c(1.5, 3.2, 2, 0.5), oma = c(0, 2, 0, 0))
  for (k in seq_along(fields)) for (i in seq_along(folders)) {
    if (i %in% available) boxpanel(results[[i]], fields[k], paste("Scenario", i)) else plot.new()
    if (i == 1) mtext(row_labels[k], side = 2, line = 3.5, cex = 0.8)
  }
  par(mar = c(0, 0, 0, 0)); plot.new()
  legend("center", LAB, fill = COL, horiz = TRUE, bty = "n", cex = 1)
  dev.off()
}
## ---- figure style: neutral, serif, drawn at the thesis text width ----
## A4 with 28 mm margins gives a 154 mm (6.06 in) text width; figures are
## drawn at that size so that 9-pt labels print at 9 pt.
TEXT_W <- 154 / 25.4
FAM_COL <- c(cox = "#34506B", rsf = "#9A5B3E")
INK <- "grey20"; GRID <- "grey88"
## Latin Modern (the thesis font), 9-pt optical size; falls back to Times if
## the fonts are not installed (macOS Quartz device).
FIG_FONT <- if (length(Sys.glob(path.expand("~/Library/Fonts/lmroman9-regular.otf")))) {
  quartzFonts(lm = c("LMRoman9-Regular", "LMRoman9-Bold", "LMRoman9-Italic",
                     "LMRoman10-BoldItalic"))
  "lm"
} else "Times"
fig_open <- function(file, height) {
  png(file.path(dest, "figures", file), width = TEXT_W, height = height, units = "in",
      res = 300, pointsize = 9, family = FIG_FONT, type = "quartz")
  par(family = FIG_FONT, fg = INK, col.axis = INK, col.lab = INK, col.main = INK, font.main = 1,
      tcl = -0.25, mgp = c(2, 0.45, 0), lwd = 0.8)
}

## Arrow plot: per scenario and model, a line from the mean entry-blind error
## (open circle) to the mean entry-aware error (filled circle). Thin capped
## whiskers show the middle 95% of replications of each fit. Errors start the
## axis at 0; C and AUC (higher is better) use the range of the data.
arrow_panel <- function(field, xlab, log = FALSE, main = "") {
  ys <- list(); k <- 0
  for (i in rev(available)) for (f in c("rsf", "cox")) {
    k <- k + 1
    ys[[k]] <- list(i = i, f = f, y = k + 1.2 * (match(i, rev(available)) - 1),
                    e0 = as_score(results[[i]][[field]][[paste0("p1_", f, "_lt")]], field),
                    eL = as_score(results[[i]][[field]][[paste0("p2_", f, "_lt")]], field))
  }
  xr <- range(unlist(lapply(ys, function(z) quantile(c(z$e0, z$eL), c(.025, .975)))))
  if (higher_better(field)) xr <- xr + c(-1, 1) * 0.04 * diff(xr)
  else if (!log) xr <- c(0, xr[2] * 1.03)
  yr <- range(vapply(ys, `[[`, 0, "y")) + c(-0.7, 0.7)
  plot(NA, xlim = xr, ylim = yr, log = if (log) "x" else "", yaxt = "n", xaxt = "n",
       bty = "n", xlab = xlab, ylab = "", main = main)
  at <- axTicks(1)
  abline(v = at, col = GRID, lwd = 0.6)
  axis(1, at = at, lwd = 0.8, lwd.ticks = 0.8)
  whisker <- function(q, y, col) {
    segments(q[1], y, q[2], y, col = col, lwd = 0.8)
    segments(q, y - 0.13, q, y + 0.13, col = col, lwd = 0.8)
  }
  for (z in ys) {
    col <- FAM_COL[[z$f]]
    whisker(quantile(z$e0, c(.025, .975)), z$y + 0.2, adjustcolor(col, 0.55))
    whisker(quantile(z$eL, c(.025, .975)), z$y - 0.2, col)
    m0 <- mean(z$e0); mL <- mean(z$eL)
    segments(m0, z$y, mL, z$y, col = adjustcolor(col, 0.6), lwd = 1.2)
    points(m0, z$y, pch = 21, bg = "white", col = col, cex = 0.9, lwd = 1)
    points(mL, z$y, pch = 21, bg = col, col = col, cex = 0.9, lwd = 1)
  }
  axis(2, at = vapply(ys, `[[`, 0, "y"), lwd = 0, las = 1, line = -0.4, cex.axis = 0.9,
       labels = vapply(ys, function(z) ifelse(z$f == "cox", "Cox", "RSF"), ""))
  sc <- unique(vapply(ys, `[[`, 0, "i"))
  mid <- vapply(sc, function(i) mean(vapply(Filter(function(z) z$i == i, ys), `[[`, 0, "y")), 0)
  mtext(paste("Scenario", sc), side = 2, at = mid, line = 2.2, las = 1, adj = 1, col = INK,
        cex = par("cex"))
  if (length(mid) > 1) abline(h = (head(mid, -1) + tail(mid, -1)) / 2, col = GRID, lwd = 0.6)
}
arrow_legend <- function() {
  par(mar = c(0, 0, 0, 0)); plot.new()
  legend("center", paste0(c("Cox", "RSF", "Entry-blind mean", "Entry-aware mean",
                            "Middle 95% of replications"), "  "),
         col = c(FAM_COL, "grey35", "grey35", "grey35"), lwd = c(1.2, 1.2, NA, NA, 0.8),
         pch = c(NA, NA, 21, 21, NA), pt.bg = c(NA, NA, "white", "grey35", NA),
         ncol = 5, bty = "n", x.intersp = 0.6, text.width = NA, seg.len = 1.4)
}
fig_open("mad-boxplots.png", 4.6)
layout(matrix(1:2, 2), heights = c(1, 0.09))
par(mar = c(3.2, 7.5, 0.5, 0.8))
arrow_panel("overall", "MAD (lower is better)")
arrow_legend(); dev.off()
fig_open("outcome-boxplots.png", 7.6)
layout(rbind(matrix(1:4, 2, byrow = TRUE), 5), heights = c(1, 1, 0.07))
par(mar = c(3.2, 7.5, 1.6, 0.6))
arrow_panel("calib_B", "Calibration error (lower is better)", main = "Calibration")
arrow_panel("brier_B", "Integrated Brier score (log scale, lower is better)", log = TRUE,
            main = "Integrated Brier score")
arrow_panel("auc_B", "Time-averaged AUC (higher is better)", main = "AUC")
arrow_panel("cindex_B", "Concordance C (higher is better)", main = "Concordance")
arrow_legend(); dev.off()
unlink(file.path(dest, "figures", c("concordance-boxplots.png", "ibs-boxplots.png", "auc-boxplots.png")))

## Calibration plot: mean predicted vs observed survival at t* per group
## on the test sample, averaged over replications. Each panel shows both
## models, entry-blind (open, dashed) and entry-aware (filled, solid), with a
## faded y = x line as the target.
fig_open("calibration-plot.png", 5.0)
layout(rbind(matrix(1:6, 2, byrow = TRUE), 7), heights = c(1, 1, 0.1))
par(mar = c(3.2, 3.2, 1.6, 0.6))
for (i in seq_along(folders)) {
  if (!(i %in% available)) { plot.new(); next }
  g <- results[[i]]$calib_B_groups
  plot(NA, xlim = c(0, 1), ylim = c(0, 1), bty = "n", las = 1, xaxt = "n", yaxt = "n",
       xlab = "Predicted survival", ylab = "Observed survival", main = sprintf("Scenario %d", i))
  abline(v = seq(0, 1, .2), h = seq(0, 1, .2), col = GRID, lwd = 0.6)
  axis(1, at = seq(0, 1, .2), lwd = 0.8); axis(2, at = seq(0, 1, .2), las = 1, lwd = 0.8)
  abline(0, 1, col = adjustcolor("grey50", 0.3), lwd = 5)
  for (fam in c("cox", "rsf")) {
    col <- FAM_COL[[fam]]; arms <- paste0(c("p1_", "p2_"), fam, "_lt")
    lines(g[[arms[1]]]$predicted, g[[arms[1]]]$observed, col = adjustcolor(col, 0.6),
          lwd = 1, lty = 2)
    points(g[[arms[1]]]$predicted, g[[arms[1]]]$observed, pch = 21, bg = "white",
           col = col, cex = 0.7)
    lines(g[[arms[2]]]$predicted, g[[arms[2]]]$observed, col = col, lwd = 1.2)
    points(g[[arms[2]]]$predicted, g[[arms[2]]]$observed, pch = 21, bg = col,
           col = col, cex = 0.7)
  }
}
par(mar = c(0, 0, 0, 0)); plot.new()
legend("center", paste0(c("Cox", "RSF", "Entry-blind", "Entry-aware", "Perfect calibration"), "  "),
       col = c(FAM_COL, "grey35", "grey35", adjustcolor("grey50", 0.3)),
       lwd = c(1.2, 1.2, 1, 1.2, 5), lty = c(1, 1, 2, 1, 1),
       pch = c(NA, NA, 21, 21, NA), pt.bg = c(NA, NA, "white", "grey35", NA),
       ncol = 5, bty = "n", x.intersp = 0.6, seg.len = 1.6)
dev.off()

## ---- supplementary figure: the true models (proportional hazards and linearity) ----
## Per scenario, from the true model only (no fits): (1) true survival curves
## of a high-risk, a typical and a low-risk subject (10th, 50th and 90th
## percentile of S(t*|x) in a large population sample); (2) the hazard ratio of
## the high- to the low-risk subject over time, flat when proportional hazards
## hold; (3) the true log cumulative hazard at t* against its best linear fit
## in X, on the line when the effect of X is linear.
true_case <- function(i) {
  folder <- folders[i]; e <- new.env()
  sys.source(file.path(run, "source", folder, "dgp.R"), envir = e)
  setup <- readRDS(file.path(run, "source", folder, "setup.rds"))
  set.seed(20261230 + i); n <- 5000L
  X <- if (i == 2) {
    xz <- e$sample_XZ(n); m <- cbind(xz$X, xz$Z); colnames(m) <- c("x1", "x2", "x3", "z1", "z2"); m
  } else if (i == 4) e$sample_X(n) else e$sample_X(n, setup$Sigma)
  t_star <- results[[i]]$t_star
  s_star <- as.vector(e$true_survival_matrix(X, t_star))
  pick <- vapply(c(.1, .5, .9), function(q) which.min(abs(s_star - quantile(s_star, q))), 1L)
  tf <- seq(setup$time_grid[1], max(setup$time_grid), length.out = 400)
  S <- e$true_survival_matrix(X[pick, , drop = FALSE], tf)
  S_bg <- e$true_survival_matrix(X[sample(n, 40), , drop = FALSE], tf)   # faint background curves
  H <- -log(S); h <- t(apply(H, 1, diff)) / rep(diff(tf), each = 3)
  y <- log(-log(s_star)); ok <- is.finite(y)           # S(t*) of exactly 0 or 1 dropped
  y <- y[ok]; X <- X[ok, , drop = FALSE]; fit <- lm(y ~ X)
  list(tf = tf, S = S, S_bg = S_bg, tm = (head(tf, -1) + tail(tf, -1)) / 2, hr = h[1, ] / h[3, ],
       y = y, yhat = fitted(fit), r2 = summary(fit)$r.squared, t_star = t_star, dropped = sum(!ok))
}
cases <- lapply(seq_along(folders), true_case)
RISK_COL <- c("#B2182B", "grey45", "#2166AC")
fig_open("true-models.png", 8.4)
layout(rbind(matrix(1:18, 6, byrow = TRUE), 19), heights = c(rep(1, 6), 0.22))
par(mar = c(2.6, 3.4, 1.4, 0.6), oma = c(0, 2.2, 0, 0))
for (i in seq_along(cases)) {
  z <- cases[[i]]; top <- i == 1
  plot(NA, xlim = range(z$tf), ylim = c(0, 1), bty = "n", las = 1, xlab = "", ylab = "",
       main = if (top) "True survival curves" else "")
  abline(h = seq(0, 1, .25), col = GRID, lwd = 0.6); abline(v = z$t_star, col = GRID, lty = 2)
  for (k in seq_len(nrow(z$S_bg))) lines(z$tf, z$S_bg[k, ], col = adjustcolor("grey60", 0.35), lwd = 0.5)
  for (k in 1:3) lines(z$tf, z$S[k, ], col = RISK_COL[k], lwd = 1.3)
  mtext("t", side = 1, line = 1.5, cex = 0.8)
  mtext(paste("Scenario", i), side = 2, line = 3.6, cex = 0.85)
  ok <- is.finite(z$hr) & z$hr > 0
  yr <- range(c(z$hr[ok], 1)); yr <- exp(log(yr) + c(-1, 1) * max(0.1, 0.05 * diff(log(yr))))
  plot(z$tm[ok], z$hr[ok], type = "l", log = "y", col = INK, lwd = 1.3, bty = "n", las = 1,
       ylim = yr, xlab = "", ylab = "", main = if (top) "Hazard ratio, high / low risk" else "")
  abline(h = 1, col = GRID, lty = 2)
  mtext("t", side = 1, line = 1.5, cex = 0.8)
  idx <- seq(1, length(z$y), by = 3)
  lim <- quantile(z$y, c(.002, .998))   # same range on both axes
  plot(z$yhat[idx], z$y[idx], pch = 16, cex = 0.25, col = adjustcolor(INK, 0.35), bty = "n",
       las = 1, xlim = lim, ylim = lim, xlab = "", ylab = "",
       main = if (top) "Linear in X? (at t*)" else "")
  abline(0, 1, col = adjustcolor("grey50", 0.5), lwd = 2)
  legend("topleft", sprintf("R\u00b2 = %.2f", z$r2), bty = "n", cex = 0.9, inset = c(-0.02, 0))
  mtext("best linear fit in X", side = 1, line = 1.5, cex = 0.8)
  mtext("true", side = 2, line = 2.2, cex = 0.8)
}
par(mar = c(0, 0, 0, 0)); plot.new()
legend("center", paste0(c("High risk", "Typical", "Low risk", "Other subjects"), "  "),
       col = c(RISK_COL, adjustcolor("grey60", 0.6)), lwd = c(1.3, 1.3, 1.3, 0.8),
       ncol = 4, bty = "n", seg.len = 1.6)
dev.off()

## ---- numbers quoted in the text ----
quote <- do.call(rbind, lapply(available, function(i) do.call(rbind, lapply(
  c("overall", "cindex", "cindex_A_surv", "cindex_B", "cindex_C_win", "brier", "brier_B",
    "auc", "auc_B", "auc_C_win", "calib_A", "calib_B"), function(fl)
  do.call(rbind, lapply(c("cox", "rsf"), function(f)
    data.frame(scenario = i, field = fl, family = f, t(stats(results[[i]], fl, f)))))))))
write.csv(quote, file.path(run, "thesis-summary.csv"), row.names = FALSE)
cat("Generated review-1 tables and figures from", run,
    if (partial) "(PARTIAL: layout test only)" else "", "\n")
