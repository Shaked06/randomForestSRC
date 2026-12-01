args <- commandArgs(TRUE); run <- args[1]; folder <- args[2]; reps <- as.integer(strsplit(args[3], ",")[[1]])
.libPaths(c(file.path(run, "library"), .libPaths()))
options(rf.cores = 1, mc.cores = 1)
source(file.path(run, "source/_common/sim_engine.R"))
source(file.path(run, "source", folder, "dgp.R"))
setup <- readRDS(file.path(run, "source", folder, "setup.rds"))
ts <- scenario_t_star(setup, sim)
for (r in reps) {
  t0 <- proc.time()
  x <- run_replication(r, setup, sim, m_test = 2000L, verify_noop = TRUE, t_star = ts)
  cat(folder, "rep", r, "elapsed", (proc.time() - t0)[["elapsed"]], "s\n")
  print(round(rbind(cindex_A = x$cindex, cindex_A_surv = x$cindex_A_surv, cindex_B = x$cindex_B,
    cindex_B_win = x$cindex_B_win, cindex_C_win = x$cindex_C_win, brier_A = x$brier, brier_B = x$brier_B,
    auc_A = x$auc, auc_B = x$auc_B, auc_B_win = x$auc_B_win, auc_C_win = x$auc_C_win,
    calib_A = x$calib_A, calib_B = x$calib_B, mad = x$overall)[, c(1, 2, 4, 6, 8)], 4))
  print(x$noop); print(x$settings)
}
