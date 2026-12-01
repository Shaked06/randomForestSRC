## Full rerun for thesis review 1: versions A, B, C of every metric.
## Usage: Rscript run_all.R <run dir> <n_rep> <n_workers>
args <- commandArgs(TRUE)
run <- normalizePath(args[1]); n_rep <- as.integer(args[2]); n_cores <- as.integer(args[3])
## Workers per scenario: 4-GB scenarios get 3, the 6-GB ones (05, 06) get 2.
workers_for <- function(folder) if (folder %in% c("05_rist_scenario3_lt", "06_rist_scenario4_lt")) 2L else n_cores
## Deadline cut (user, 2026-11-25): fewer replications for scenarios 04-06; checkpoints allow topping up to 100 later.
reps_for <- function(folder) switch(folder, "04_rist_scenario2_lt" = 20L, "05_rist_scenario3_lt" = 12L, "06_rist_scenario4_lt" = 12L, n_rep)
.libPaths(c(file.path(run, "library"), .libPaths()))
options(rf.cores = 1, mc.cores = 1)
cat("START", format(Sys.time(), tz = "UTC", usetz = TRUE), "reps", n_rep, "workers", n_cores, "\n")
source(file.path(run, "source/_common/sim_engine.R"))
provenance <- simulation_package_provenance()
saveRDS(provenance, file.path(run, "package-provenance.rds"))
folders <- sort(basename(dirname(Sys.glob(file.path(run, "source", "0*", "setup.rds")))))
for (folder in folders) {
  out <- file.path(run, "results", folder, "results_phases.rds")
  if (file.exists(out)) { cat("SCENARIO", folder, "already done\n"); next }
  cat("\nSCENARIO", folder, "started", format(Sys.time()), "\n")
  source(file.path(run, "source/_common/sim_engine.R"))
  source(file.path(run, "source", folder, "dgp.R"))
  setup <- readRDS(file.path(run, "source", folder, "setup.rds"))
  checkpoint <- file.path(run, "checkpoints", folder)
  dir.create(checkpoint, recursive = TRUE, showWarnings = FALSE)
  dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE)
  Sys.setenv(RFSRC_THESIS_CHECKPOINT_DIR = checkpoint,
             RFSRC_THESIS_SCENARIO_SOURCE = file.path(run, "source", folder))
  source(file.path(run, "checkpoint_worker.R"))   # parent must hold the wrapper: parLapply ships it
  sources <- c(file.path(run, "source/_common/sim_engine.R"),
               file.path(run, "source", folder, "dgp.R"), file.path(run, "checkpoint_worker.R"))
  t0 <- Sys.time()
  result <- run_experiment(reps_for(folder), setup, sim, sources, m_test = 2000L, n_cores = workers_for(folder),
                           verify_noop = FALSE, package_provenance = provenance)
  result$run_provenance <- list(
    engine_md5 = unname(tools::md5sum(sources[1])), dgp_md5 = unname(tools::md5sum(sources[2])),
    setup_md5 = unname(tools::md5sum(file.path(run, "source", folder, "setup.rds"))),
    n_cores = workers_for(folder),
    verify_noop = "first replications of scenario 01 only (checked); later replications reuse the zero-entry fit",
    wall_seconds = as.numeric(difftime(Sys.time(), t0, units = "secs")),
    completed_utc = format(Sys.time(), tz = "UTC", usetz = TRUE))
  saveRDS(result, out)
  cat("SCENARIO", folder, "completed", format(Sys.time()), "\n")
}
cat("ALL SCENARIOS COMPLETED\n")
