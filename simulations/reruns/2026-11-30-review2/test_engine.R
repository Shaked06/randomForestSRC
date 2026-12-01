## Unit tests for the review-2 engine. Usage: Rscript test_engine.R <run dir> source/_common/sim_engine.review1.R source/_common/sim_engine.R
## Small settings (n = 1500, 100 trees, 200 test subjects) so all six scenarios run in minutes.
args <- commandArgs(TRUE); run <- normalizePath(args[1]); old_src <- args[2]; new_src <- args[3]
.libPaths(c(file.path(run, "library"), .libPaths()))
suppressMessages({ library(randomForestSRC); library(survival) })
options(rf.cores = 1)
ok <- function(cond, msg) { if (!isTRUE(cond)) stop("FAIL: ", msg, call. = FALSE); cat("ok  ", msg, "\n") }
load_engine <- function(src) { e <- new.env(); sys.source(src, envir = e); e }
E_old <- load_engine(old_src); E_new <- load_engine(new_src)
small <- function(setup) {
  setup$rsf_hp$ntree <- 100; setup$ltrc$n_ltrc <- 1500L; setup$ltrc$n_pool <- 8000L
  setup$meta$master_seed <- 12345L; setup
}
OLD_FIELDS <- c("overall", "by_time", "cindex", "cindex_A_surv", "brier", "auc", "calib_A",
                "cindex_B", "cindex_B_win", "brier_B", "auc_B", "auc_B_win", "calib_B",
                "cindex_C_win", "auc_C_win", "settings")

for (folder in sort(list.files(file.path(run, "source"), pattern = "^0"))) {
  tag <- substr(folder, 1, 2)
  env <- new.env(); sys.source(file.path(run, "source", folder, "dgp.R"), envir = env)
  sim <- env$sim; setup <- small(readRDS(file.path(run, "source", folder, "setup.rds")))
  a <- E_old$run_replication(1L, setup, sim, m_test = 200L)
  b <- E_new$run_replication(1L, setup, sim, m_test = 200L)

  ## 1. Regression: every existing output is unchanged.
  same <- vapply(OLD_FIELDS, function(f) isTRUE(all.equal(a[[f]], b[[f]], tolerance = 0)), TRUE)
  ok(all(same), paste(tag, "existing outputs identical to the old engine",
                      if (!all(same)) paste("(differ:", paste(OLD_FIELDS[!same], collapse = ","), ")") else ""))

  ## 2. Signed bias: consistent with the stored curves and with MAD.
  ok(identical(names(b$bias), E_new$ARM_KEYS) && all(abs(b$bias) <= b$overall + 1e-12),
     paste(tag, "signed bias per arm, |bias| <= MAD"))
  ok(isTRUE(all.equal(unname(rowMeans(b$bias_by_time)), unname(b$bias))),
     paste(tag, "bias equals the mean of its time curve"))
  ok(b$bias[["p1_rsf_lt"]] > 0 && b$bias[["p1_cox_lt"]] > 0,
     paste(tag, "entry-blind fits predict too much survival (positive bias)"))

  ## 3. Extra rows.
  x <- b$extra
  ok(identical(rownames(x), c("ref_cox", "ref_rsf", "km_blind", "km_aware", "truth")),
     paste(tag, "extra rows present"))
  ok(x["truth", "overall"] == 0 && x["truth", "bias"] == 0, paste(tag, "true model: MAD 0, bias 0"))
  ok(abs(x["km_aware", "bias"]) < abs(x["km_blind", "bias"]),
     paste(tag, "entry-aware KM less biased than entry-blind KM"))
  ok(abs(x["km_blind", "cindex_B"] - 0.5) < 1e-12, paste(tag, "KM ranks at chance (C error 0.5)"))
  ok(x["truth", "brier_B"] <= min(b$brier_B) + 1e-12 || x["truth", "brier_B"] <= min(x[-5, "brier_B"]),
     paste(tag, "true model has the lowest IBS"))
  ok(all(is.finite(x)), paste(tag, "all extra metrics finite"))

  ## 4. Timings and settings.
  ok(all(b$fit_seconds >= 0) && length(b$fit_seconds) == 6, paste(tag, "six fit times recorded"))
  ok(all(b$hp_used[, "nodesize"] == setup$rsf_hp$nodesize), paste(tag, "shared settings used by default"))

  ## 5. Per-fit settings: aware nodesize changes only the aware RSF arm.
  s2 <- setup; s2$rsf_hp_aware <- modifyList(setup$rsf_hp, list(nodesize = 50))
  c2 <- E_new$run_replication(1L, s2, sim, m_test = 200L)
  ok(c2$hp_used["aware", "nodesize"] == 50 &&
     c2$overall[["p1_rsf_lt"]] == b$overall[["p1_rsf_lt"]] &&
     c2$overall[["p2_cox_lt"]] == b$overall[["p2_cox_lt"]] &&
     c2$overall[["p2_rsf_lt"]] != b$overall[["p2_rsf_lt"]],
     paste(tag, "rsf_hp_aware changes only the entry-aware forest"))
}

## 6. Combining replications keeps the new fields.
folder <- "01_cox_random_forerst_lt"
env <- new.env(); sys.source(file.path(run, "source", folder, "dgp.R"), envir = env)
setup <- small(readRDS(file.path(run, "source", folder, "setup.rds")))
res <- lapply(1:2, E_new$run_replication, setup = setup, sim = env$sim, m_test = 200L)
cmb <- E_new$combine_replications(res, setup, env$sim, E_new$scorer_mad_vs_truth, 200L,
                                  setup$time_grid[50], NULL)
ok(nrow(cmb$bias) == 2 && nrow(cmb$fit_seconds) == 2 && nrow(cmb$extra$truth) == 2 &&
   identical(dim(cmb$bias_by_time), dim(cmb$by_time)), "combine_replications keeps the new fields")
cat("ALL ENGINE TESTS PASSED\n")
