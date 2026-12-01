## Checks before the review-2 pilot. Usage: Rscript test_pilot.R <run dir>
args <- commandArgs(TRUE); run <- normalizePath(args[1])
.libPaths(c(file.path(run, "library"), .libPaths()))
suppressMessages(source(file.path(run, "source/_common/sim_engine.R")))
ok <- function(cond, msg) { if (!isTRUE(cond)) stop("FAIL: ", msg, call. = FALSE); cat("ok  ", msg, "\n") }

## 1. The installed package is the committed build with the Uno change.
ok(readLines(file.path(run, "package_commit.txt")) == "812f6dc", "package commit is 812f6dc")
d0 <- data.frame(time = c(2, 3, 4, 5, 6, 7), status = c(1, 1, 0, 1, 1, 0), x = 1:6)
f0 <- rfsrc(Surv(time, status) ~ x, d0, ntree = 5, entry.time = c(0, .5, 1, 0, 1, 2), seed = -1)
ok(is.null(f0$forest$uno.weights), "Uno weights are off when entry times are positive")
f1 <- rfsrc(Surv(time, status) ~ x, d0, ntree = 5, seed = -1)
ok(!is.null(f1$forest$uno.weights), "Uno weights still on without entry times")

for (folder in sort(list.files(file.path(run, "source"), pattern = "^0"))) {
  env <- new.env(); sys.source(file.path(run, "source", folder, "dgp.R"), envir = env)
  sim <- env$sim; setup <- readRDS(file.path(run, "source", folder, "setup.rds"))
  tag <- substr(folder, 1, 2)
  ## 2. Training sample: truncated, entry before observed time.
  set.seed(1); tr <- sim$draw_train(setup)
  ok(nrow(tr) == setup$ltrc$n_ltrc && all(tr$entry <= tr$time) && any(tr$entry > 0),
     paste(tag, "training sample: n, entry <= time, positive entries"))
  ## 3. Same seed gives the same training sample (blind and aware share data).
  set.seed(1); tr2 <- sim$draw_train(setup)
  ok(identical(tr, tr2), paste(tag, "same seed -> same training sample"))
  ## 4. Reference sample: cU = 0 gives entry 0 for everyone, same size, censoring present.
  s0 <- setup; s0$ltrc$cU <- 0; s0$ltrc$cL <- 0
  set.seed(2); rf <- sim$draw_train(s0)
  ok(nrow(rf) == setup$ltrc$n_ltrc && all(rf$entry == 0) && mean(rf$status == 0) > 0.05,
     sprintf("%s reference sample: entry 0, n ok, censored %.0f%% (training %.0f%%)",
             tag, 100 * mean(rf$status == 0), 100 * mean(tr$status == 0)))
  ## 5. Reference sample is untruncated: its event-time distribution has more short times.
  ok(median(rf$time) < median(tr$time), paste(tag, "reference sample has shorter times (no truncation)"))
}
cat("ALL CHECKS PASSED\n")
