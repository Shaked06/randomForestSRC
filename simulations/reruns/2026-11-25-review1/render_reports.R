## Re-render the six stage1_main.Rmd reports and RESULTS.Rmd from this run.
## Usage (from the repository root):
##   Rscript simulations/reruns/2026-11-25-review1/render_reports.R
## Works on copies under <run>/render/; the original Rmd files are not changed.
## No models are fitted. HTML goes to <run>/html/.
repo <- normalizePath(".", mustWork = TRUE)
run <- file.path(repo, "simulations/reruns/2026-11-25-review1")
src <- file.path(repo, "simulations")
work <- file.path(run, "render", "simulations")
out <- file.path(run, "html")
unlink(file.path(run, "render"), recursive = TRUE)
dir.create(file.path(work, "_common"), recursive = TRUE)
dir.create(out, showWarnings = FALSE)

if (!rmarkdown::pandoc_available()) {
  Sys.setenv(RSTUDIO_PANDOC = "/Applications/RStudio.app/Contents/Resources/app/quarto/bin/tools/aarch64")
  rmarkdown::find_pandoc(cache = FALSE)
}
stopifnot(rmarkdown::pandoc_available())
options(bitmapType = "quartz")

scenarios <- sort(basename(dirname(Sys.glob(file.path(run, "source", "0*", "setup.rds")))))
stopifnot(length(scenarios) == 6L)
only <- Sys.getenv("ONLY_SCENARIO")   # layout test: render one scenario, skip RESULTS
if (nzchar(only)) scenarios <- only
results <- lapply(scenarios, function(s) readRDS(file.path(run, "results", s, "results_phases.rds")))
names(results) <- scenarios
data_files <- c(Sys.glob(file.path(run, "results", "*", "*.rds")),
                Sys.glob(file.path(run, "checkpoints", "*", "*.rds")))
before <- tools::md5sum(data_files)

## Manifest read by the reports.
jsonlite::write_json(list(
  state = "complete",
  source_commit = readLines(file.path(run, "package_commit.txt"))[1],
  training_subjects_per_replication = 5000L,
  trees_per_forest = 500L,
  test_subjects_per_replication = 2000L,
  n_rep = vapply(results, function(r) as.integer(r$n_rep), 1L),
  completed_utc = max(vapply(results, function(r) r$run_provenance$completed_utc, ""))),
  file.path(run, "manifest.json"), auto_unbox = TRUE, pretty = TRUE)

## ---- shared code: copies with the checks adapted to this run ----
file.copy(file.path(run, "source/_common/sim_engine.R"), file.path(work, "_common"))
report <- readLines(file.path(src, "_common/sim_report.R"))
report <- gsub("max(res$noop$cox)", "max(res$noop$cox, na.rm = TRUE)", report, fixed = TRUE)
report <- gsub("max(res$noop$rsf)", "max(res$noop$rsf, na.rm = TRUE)", report, fixed = TRUE)
writeLines(report, file.path(work, "_common/sim_report.R"))
writeLines(c(
  "## Loader for the review-1 run: replication counts differ by scenario, and the",
  "## zero-entry check ran only in the first replications of Scenario 1 (NA elsewhere).",
  "read_completed_simulation <- function(run_dir, scenario) {",
  "  run_dir <- normalizePath(run_dir, mustWork = TRUE)",
  "  manifest <- jsonlite::read_json(file.path(run_dir, 'manifest.json'), simplifyVector = TRUE)",
  "  stopifnot(identical(manifest$state, 'complete'))",
  "  result_file <- file.path(run_dir, 'results', scenario, 'results_phases.rds')",
  "  setup_file <- file.path(run_dir, 'source', scenario, 'setup.rds')",
  "  result <- readRDS(result_file); setup <- readRDS(setup_file)",
  "  stopifnot(identical(result$package_provenance, readRDS(file.path(run_dir, 'package-provenance.rds'))),",
  "            identical(result$run_provenance$setup_md5, unname(tools::md5sum(setup_file))),",
  "            nrow(result$noop) == result$n_rep,",
  "            all(result$noop$rsf == 0, na.rm = TRUE), all(result$noop$cox < 1e-8, na.rm = TRUE))",
  "  for (field in c('overall', 'cindex', 'brier', 'auc', 'cindex_B', 'brier_B', 'auc_B',",
  "                  'calib_A', 'calib_B', 'cindex_C_win', 'auc_C_win'))",
  "    stopifnot(nrow(result[[field]]) == result$n_rep)",
  "  list(result = result, setup = setup, manifest = manifest, result_file = result_file)",
  "}"), file.path(work, "_common/sim_results.R"))

## ---- section added to every scenario report ----
versions_section <- readLines(textConnection('
# Evaluation versions A, B and C

The scores above (C-index, Brier, AUC) are **version A**: they are computed on
the truncated training sample itself, with entry-aware risk sets. Two more
versions are reported here.

- **Version B (time zero):** each replication also draws `r format(res$m_test, big.mark = ",")`
  *untruncated* test subjects with their true event times. The scores are computed
  on them with no censoring. This is only possible in a simulation.
- **Version C (inverse-probability weighting):** uses the same truncated training
  data and predictions as version A, but weights each subject by the inverse of
  its estimated probability of being observed (Hartman et al. 2023; Li et al. 2025).
  It is computed on the time window between the 10th and 90th percentiles of
  the observed event times, so it is compared with version B on the same window.

## Concordance error (1 - C)

```{r ver-cindex, cache=FALSE}
ver_tab <- function(fields, labels) do.call(rbind, lapply(seq_along(fields), function(k)
  cbind(version = labels[k], paired_shift(res, field = fields[k]))))
ver_tab(c("cindex", "cindex_B", "cindex_B_win", "cindex_C_win"),
        c("A", "B", "B (window)", "C (window)"))
```

```{r ver-cindex-box, cache=FALSE, fig.width=7.5, fig.height=4.5}
plot_phases_box(res, field = "cindex_B", ylab = "Concordance error, version B")
```

## Integrated Brier score

```{r ver-brier, cache=FALSE}
ver_tab(c("brier", "brier_B"), c("A", "B"))
```

```{r ver-brier-box, cache=FALSE, fig.width=7.5, fig.height=4.5}
plot_phases_box(res, field = "brier_B", ylab = "Integrated Brier score, version B")
```

## AUC error (1 - mean AUC)

```{r ver-auc, cache=FALSE}
ver_tab(c("auc", "auc_B", "auc_B_win", "auc_C_win"), c("A", "B", "B (window)", "C (window)"))
```

## Calibration at t*

Subjects are split into ten equal groups by predicted survival at
t* = `r round(res$t_star, 3)` (the population median event time). The
calibration error is the size-weighted mean gap between predicted and observed
survival in the groups.

```{r ver-calib, cache=FALSE}
ver_tab(c("calib_A", "calib_B"), c("A", "B"))
```

```{r ver-calib-plot, cache=FALSE, fig.width=6, fig.height=6}
arms <- c("p1_cox_lt", "p2_cox_lt", "p1_rsf_lt", "p2_rsf_lt")
cols <- c("#9ecae1", "#08519c", "#fdae6b", "#a63603")
g <- res$calib_B_groups
rng <- range(unlist(lapply(g[arms], unlist)), na.rm = TRUE)
plot(NA, xlim = rng, ylim = rng, xlab = "Mean predicted survival",
     ylab = "Observed survival (test sample)", las = 1,
     main = "Calibration at t*, version B (mean over replications)")
abline(0, 1, lty = 2, col = "grey60")
for (a in seq_along(arms)) lines(g[[arms[a]]]$predicted, g[[arms[a]]]$observed,
                                 type = "b", pch = 19, col = cols[a], lwd = 1.5)
legend("topleft", c("Cox, entry 0", "Cox, entry used", "RSF, entry 0", "RSF, entry used"),
       col = cols, lwd = 2, pch = 19, bty = "n")
```

'))

for (s in scenarios) {
  dir.create(file.path(work, s))
  file.copy(file.path(run, "source", s, c("dgp.R", "setup.rds")), file.path(work, s))
  lines <- readLines(file.path(src, s, "stage1_main.Rmd"))
  lines <- sub('^  results_run: .*$', sprintf('  results_run: "%s"', run), lines)
  lines <- sub('^  m_test: .*$', '  m_test: 2000', lines)
  drop <- grep("^Both gaps are the largest discrepancy|^grid points, so a zero here is a statement", lines)
  if (length(drop)) lines <- lines[-drop]
  at <- grep("^# What we have", lines)
  stopifnot(length(at) == 1L)
  lines <- c(lines[seq_len(at - 1)], versions_section, lines[at:length(lines)])
  ## Say what the zero-entry table covers in this run.
  noop_at <- grep("^noop_table\\(res\\)", lines)
  lines <- append(lines, c("cat(sprintf('Zero-entry check made in %d of %d replications.\\n', sum(!is.na(res$noop$rsf)), res$n_rep))"), after = noop_at)
  writeLines(lines, file.path(work, s, "stage1_main.Rmd"))
  cat("Rendering", s, "\n")
  rmarkdown::render(file.path(work, s, "stage1_main.Rmd"),
                    output_dir = file.path(out, s), output_file = "stage1_main.html",
                    params = list(recompute = FALSE),
                    envir = new.env(parent = globalenv()), quiet = TRUE)
}

if (nzchar(only)) quit(save = "no")
## ---- RESULTS.Rmd ----
res_rmd <- readLines(file.path(src, "RESULTS.Rmd"))
res_rmd <- gsub('file.path("reruns", "2026-11-06-1802cc3")', sprintf('"%s"', run), res_rmd, fixed = TRUE)
res_rmd <- gsub("result$n_rep == run_manifest$n_rep,", "", res_rmd, fixed = TRUE)
res_rmd <- gsub("identical(result$run_provenance$source_commit, run_manifest$source_commit),", "", res_rmd, fixed = TRUE)
res_rmd <- gsub("all(result$noop$rsf == 0), all(result$noop$cox < 1e-8))",
                "all(result$noop$rsf == 0, na.rm = TRUE), all(result$noop$cox < 1e-8, na.rm = TRUE))", res_rmd, fixed = TRUE)
res_rmd <- gsub("fitted independently to check their survival-curve agreement in every replication.",
                "fitted independently to check their survival-curve agreement, in the first replications of scenario 01.",
                res_rmd, fixed = TRUE)
res_rmd <- gsub("> All completed results passed independent zero-entry checks:",
                "> All zero-entry checks made in this run passed:", res_rmd, fixed = TRUE)
res_rmd <- gsub("max(r$noop$rsf)", "max(r$noop$rsf, na.rm = TRUE)", res_rmd, fixed = TRUE)
res_rmd <- gsub("max(r$noop$cox)", "max(r$noop$cox, na.rm = TRUE)", res_rmd, fixed = TRUE)
res_rmd <- gsub('metrics <- c(overall = "MAD", cindex = "C-idx", brier = "CRPS", auc = "AUC err")',
                'metrics <- c(overall = "MAD", calib_B = "Calib B", cindex = "C-idx A", cindex_B = "C-idx B", brier = "IBS A", brier_B = "IBS B", auc = "AUC err A", auc_B = "AUC err B")',
                res_rmd, fixed = TRUE)
res_rmd <- gsub("reruns/2026-11-06-1802cc3/summary.csv", "thesis-summary.csv", res_rmd, fixed = TRUE)
res_rmd <- gsub("reruns/2026-11-06-1802cc3/results/<scenario>/results_phases.rds",
                "results/<scenario>/results_phases.rds (review-1 run)", res_rmd, fixed = TRUE)
res_rmd <- gsub("../docs/summary_hebrew.md", file.path(repo, "docs/summary_hebrew.md"), res_rmd, fixed = TRUE)
res_rmd <- gsub("[the simulation overview](README.md)",
                sprintf("[the simulation overview](%s)", file.path(src, "README.md")), res_rmd, fixed = TRUE)
## Replace the hand-written findings paragraph (written for the earlier run) with the data.
i <- grep("^Curve accuracy improves in all six scenarios", res_rmd)
j <- grep("^survival-curve improvement\\.$", res_rmd)
stopifnot(length(i) == 1L, length(j) == 1L)
res_rmd <- c(res_rmd[seq_len(i - 1)],
  "\"A\" columns are computed on the truncated training sample; \"B\" columns on an",
  "untruncated test sample of 2,000 subjects per replication with true event times.",
  "Calibration is the version-B calibration error at the population median event",
  "time. The paired per-scenario details, including version C, are in the scenario",
  "reports below.",
  res_rmd[(j + 1):length(res_rmd)])
i <- grep("^MAD compares unconditioned predictions", res_rmd)
j <- grep("^extension, rather than an estimator prescribed", res_rmd)
stopifnot(length(i) == 1L, length(j) == 1L)
res_rmd <- res_rmd[-(i:j)]
res_rmd <- c(res_rmd, "",
  "```{r plot-extra, fig.width=7, fig.height=4}",
  "plot_metric_bars(\"calib_B\", \"Calibration error at t*, version B\")",
  "plot_metric_bars(\"cindex_B\", \"Concordance error, version B\")",
  "plot_metric_bars(\"brier_B\", \"Integrated Brier score, version B\")",
  "plot_metric_bars(\"auc_B\", \"AUC error, version B\")",
  "```")
writeLines(res_rmd, file.path(work, "RESULTS.Rmd"))
cat("Rendering RESULTS.Rmd\n")
rmarkdown::render(file.path(work, "RESULTS.Rmd"), output_format = "html_document",
                  output_dir = out, output_file = "RESULTS.html",
                  envir = new.env(parent = globalenv()), quiet = TRUE)

stopifnot(identical(before, tools::md5sum(data_files)))
cat("Rendered 6 scenario reports and RESULTS.html into", out,
    "; result and checkpoint files unchanged.\n")
