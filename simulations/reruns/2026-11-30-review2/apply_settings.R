## Write the pilot's best forest settings into each scenario's setup.rds
## (rsf_hp_blind / rsf_hp_aware / rsf_hp_ref). The review-1 setup is kept as setup.review1.rds.
## Usage: Rscript apply_settings.R <run dir>
run <- normalizePath(commandArgs(TRUE)[1])
best <- readRDS(file.path(run, "pilot-summary.rds"))$best
for (folder in unique(best$folder)) {
  f <- file.path(run, "source", folder, "setup.rds"); bak <- sub("setup.rds$", "setup.review1.rds", f)
  if (!file.exists(bak)) file.copy(f, bak)
  setup <- readRDS(bak)
  for (fit in c("blind", "aware", "ref")) {
    b <- best[best$folder == folder & best$fit == fit, ]
    stopifnot(nrow(b) == 1)
    setup[[paste0("rsf_hp_", fit)]] <- list(ntree = setup$rsf_hp$ntree, mtry = as.integer(b$mtry),
                                             nodesize = as.integer(b$nodesize))
  }
  setup$meta$tuned_on <- "review-2 pilot: nodesize x mtry per fit, lowest mean MAD over 3 reps"
  saveRDS(setup, f)
  cat(folder, sprintf("blind %d/%d  aware %d/%d  ref %d/%d (nodesize/mtry)\n",
      setup$rsf_hp_blind$nodesize, setup$rsf_hp_blind$mtry, setup$rsf_hp_aware$nodesize,
      setup$rsf_hp_aware$mtry, setup$rsf_hp_ref$nodesize, setup$rsf_hp_ref$mtry))
}
