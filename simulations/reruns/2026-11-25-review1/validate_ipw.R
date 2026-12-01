## Check version C (IPW) against version B using the TRUE risk score, so the
## only differences are estimator bias and noise. No forests are fitted.
args <- commandArgs(TRUE); run <- args[1]
.libPaths(c(file.path(run, "library"), .libPaths()))
source(file.path(run, "source/_common/sim_engine.R"))
out <- list()
for (folder in c("01_cox_random_forerst_lt", "03_rist_scenario1_lt", "05_rist_scenario3_lt", "06_rist_scenario4_lt")) {
  source(file.path(run, "source", folder, "dgp.R"))
  setup <- readRDS(file.path(run, "source", folder, "setup.rds"))
  tg <- setup$time_grid; tau <- if (is.null(setup$tau)) Inf else setup$tau
  for (r in 1:5) {
    set.seed(100 + r)
    tr <- sim$draw_train(setup); xn <- setdiff(names(tr), c("entry", "time", "status"))
    Xtr <- as.matrix(tr[, xn]); Str <- sim$truth(Xtr, tg, setup)
    Mtr <- cbind(true = rowSums(-log(pmax(Str, 1e-300))))
    Xte <- sim$draw_test(setup, 4000L); colnames(Xte) <- xn
    Tte <- sim$draw_test_time(Xte, setup); Ste <- sim$truth(Xte, tg, setup)
    Mte <- cbind(true = rowSums(-log(pmax(Ste, 1e-300))))
    lo <- quantile(tr$time[tr$status == 1], .1); hi <- quantile(tr$time[tr$status == 1], .9)
    pf <- pi_hat_fun(tr$entry, tr$time, tr$status, tau); pev <- pf(tr$time[tr$status == 1])
    win <- tg >= lo & tg <= hi
    out[[length(out) + 1]] <- data.frame(folder, r,
      C_A = get.cindex(tr$time, tr$status, Mtr[, 1], entry = tr$entry),
      C_B_win = cindex_B(Tte, Mte, lo, hi), C_C_win = cindex_C(tr$time, tr$status, tr$entry, Mtr, pev, lo, hi),
      AUC_B_win = 1 - trapz_mean(tg[win], auc_B_curve(Ste, Tte, tg)[win]),
      AUC_C_win = 1 - trapz_mean(tg[win], auc_C_curve(Str, tr$time, tr$status, tr$entry, pev, tg)[win]))
  }
}
res <- do.call(rbind, out)
print(aggregate(. ~ folder, res[, -2], mean), digits = 4)
print(aggregate(. ~ folder, res[, -2], sd), digits = 2)
