## Wraps run_replication so each finished replication is saved atomically
## and reused if the run is restarted.
.thesis_original_replication <- run_replication
run_replication <- function(rep_id, setup, sim, scorer = scorer_mad_vs_truth,
                            m_test = 2000L, verify_noop = FALSE, t_star = NULL, ...) {
  directory <- Sys.getenv("RFSRC_THESIS_CHECKPOINT_DIR")
  input <- Sys.getenv("RFSRC_THESIS_SCENARIO_SOURCE")
  key <- tools::md5sum(c(file.path(input, c("setup.rds", "dgp.R")),
                         file.path(dirname(input), "_common", "sim_engine.R")))
  provenance <- simulation_package_provenance()
  path <- file.path(directory, sprintf("rep-%03d.rds", rep_id))
  validate <- function(checkpoint) {
    stopifnot(identical(checkpoint$rep_id, as.integer(rep_id)),
              identical(unname(checkpoint$input_md5), unname(key)),
              identical(checkpoint$package_provenance, provenance))
    result <- checkpoint$result
    if (isTRUE(checkpoint$verify_noop)) stopifnot(result$noop["rsf"] == 0, result$noop["cox"] < 1e-8)
    for (field in c("overall", "cindex", "brier", "auc", "cindex_B", "brier_B", "auc_B",
                    "calib_A", "calib_B", "cindex_C_win")) {
      stopifnot(length(result[[field]]) == 8L, all(is.finite(result[[field]])))
    }
    ## review 2 additions
    stopifnot(length(result$bias) == 8L, all(is.finite(result$bias)),
              identical(dim(result$extra), c(5L, 6L)), all(is.finite(result$extra)),
              length(result$fit_seconds) == 6L)
    result
  }
  if (file.exists(path)) return(validate(readRDS(path)))
  cat(format(Sys.time()), "replication", rep_id, "started\n",
      file = file.path(directory, "progress.log"), append = TRUE)
  t0 <- proc.time()
  result <- .thesis_original_replication(rep_id, setup, sim, scorer, m_test, verify_noop, t_star)
  timing <- proc.time() - t0
  checkpoint <- list(rep_id = as.integer(rep_id), result = result,
    elapsed_seconds = unname(timing["elapsed"]), verify_noop = verify_noop,
    package_provenance = provenance, input_md5 = key)
  validate(checkpoint)
  temporary <- paste0(path, ".tmp-", Sys.getpid())
  saveRDS(checkpoint, temporary)
  stopifnot(file.rename(temporary, path))
  cat(format(Sys.time()), "replication", rep_id, "completed in", checkpoint$elapsed_seconds, "seconds\n",
      file = file.path(directory, "progress.log"), append = TRUE)
  result
}
