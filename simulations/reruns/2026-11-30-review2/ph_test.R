## PH test (cox.zph, global) on the exact training samples of the thesis run.
## (a) entry-aware Cox with linear X, as fitted in the thesis;
## (b) entry-aware Cox with the true log hazard ratio as the only covariate
##     (Scenarios 1, 3, 4 only, where a single true risk score exists).
args <- commandArgs(TRUE); run <- normalizePath(args[1]); R <- as.integer(args[2])
.libPaths(c(file.path(run, "library"), .libPaths()))
suppressPackageStartupMessages({ library(survival); library(parallel) })
true_lp <- list(
  "01_cox_random_forerst_lt" = function(X, setup) drop(X %*% (if (is.null(setup$beta)) BETA else setup$beta)),
  "03_rist_scenario1_lt"     = function(X, setup) -drop(X %*% BETA),
  "04_rist_scenario2_lt"     = function(X, setup) -log(mu_link(X)))
folders <- sort(basename(dirname(Sys.glob(file.path(run, "source", "0*", "setup.rds")))))
out <- list()
for (f in folders) {
  res <- mclapply(seq_len(R), function(r) {
    e <- new.env()
    sys.source(file.path(run, "source/_common/sim_engine.R"), envir = e)
    sys.source(file.path(run, "source", f, "dgp.R"), envir = e)
    setup <- readRDS(file.path(run, "source", f, "setup.rds"))
    set.seed(setup$meta$master_seed + 1000L + r)
    train <- e$sim$draw_train(setup)
    xn <- setdiff(names(train), c("entry", "time", "status"))
    fa <- coxph(as.formula(paste("Surv(entry, time, status) ~", paste(xn, collapse = "+"))), data = train)
    pa <- cox.zph(fa)$table["GLOBAL", "p"]
    pb <- NA_real_
    if (f %in% names(true_lp)) {
      X <- as.matrix(train[, xn]); environment(true_lp[[f]]) <- e
      train$lp <- true_lp[[f]](X, setup)
      fb <- coxph(Surv(entry, time, status) ~ lp, data = train)
      pb <- cox.zph(fb)$table["GLOBAL", "p"]
      if (r == 1) cat(f, "true-score coef (should be ~1):", round(coef(fb), 3), "\n")
    }
    c(pa = pa, pb = pb)
  }, mc.cores = 6)
  m <- do.call(rbind, res)
  out[[f]] <- m
  cat(sprintf("%s  reject(a)=%3.0f%%  reject(b)=%s%%  median p(a)=%.3g\n", f,
      100 * mean(m[, "pa"] < 0.05),
      if (all(is.na(m[, "pb"]))) "  -" else sprintf("%3.0f", 100 * mean(m[, "pb"] < 0.05)),
      median(m[, "pa"])))
}
saveRDS(out, args[3])
