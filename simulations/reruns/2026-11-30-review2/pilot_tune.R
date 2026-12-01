## Pilot: choose nodesize x mtry for each forest fit before the review-2 rerun.
## Fits: blind (entry 0), aware (true entry), ref (untruncated sample, entry 0,
## same residual censoring). Criterion: MAD against the true curves on a test
## sample from the source population. Each (scenario, rep, fit) job is saved to
## pilot/<scenario>_r<rep>_<fit>.rds, so a restart skips finished jobs.
## Usage: Rscript pilot_tune.R <run dir> <n_rep> <n_workers>
args <- commandArgs(TRUE)
run <- normalizePath(args[1]); n_rep <- as.integer(args[2]); n_workers <- as.integer(args[3])
.libPaths(c(file.path(run, "library"), .libPaths()))
options(rf.cores = 1, mc.cores = 1)
suppressMessages({ source(file.path(run, "source/_common/sim_engine.R")); library(parallel) })
## Smoke mode (tests): PILOT_OUT, PILOT_NODESIZE, PILOT_NTREE, PILOT_MTEST override the defaults.
out_dir <- Sys.getenv("PILOT_OUT", file.path(run, "pilot")); dir.create(out_dir, showWarnings = FALSE)

NODESIZE <- as.numeric(strsplit(Sys.getenv("PILOT_NODESIZE", "6,15,30,50,80,120,200"), ",")[[1]])
M_TEST <- as.integer(Sys.getenv("PILOT_MTEST", "1000"))
NTREE <- if (nzchar(Sys.getenv("PILOT_NTREE"))) as.integer(Sys.getenv("PILOT_NTREE")) else NULL
folders <- sort(list.files(file.path(run, "source"), pattern = "^0"))
jobs <- expand.grid(fit = c("blind", "aware", "ref"), rep = seq_len(n_rep),
                    folder = folders, stringsAsFactors = FALSE)
jobs$file <- file.path(out_dir, sprintf("%s_r%d_%s.rds", substr(jobs$folder, 1, 2), jobs$rep, jobs$fit))
jobs <- jobs[!file.exists(jobs$file), ]
cat("START", format(Sys.time()), "jobs to run:", nrow(jobs), "\n")

one <- function(j) {
  job <- jobs[j, ]
  env <- new.env(); sys.source(file.path(run, "source", job$folder, "dgp.R"), envir = env)
  sim <- env$sim; setup <- readRDS(file.path(run, "source", job$folder, "setup.rds"))
  tg <- setup$time_grid; sc <- as.integer(substr(job$folder, 1, 2))
  ## same training sample for blind and aware; separate draw for ref
  set.seed(700000 + 100 * sc + job$rep)
  tr <- sim$draw_train(setup)
  Xte <- sim$draw_test(setup, M_TEST)
  if (job$fit == "ref") {
    set.seed(800000 + 100 * sc + job$rep)
    s0 <- setup; s0$ltrc$cU <- 0; s0$ltrc$cL <- 0
    tr <- sim$draw_train(s0)
  }
  xn <- setdiff(names(tr), c("entry", "time", "status"))
  colnames(Xte) <- xn; Xdf <- as.data.frame(Xte); Strue <- sim$truth(Xte, tg, setup)
  e <- if (job$fit == "aware") tr$entry else rep(0, nrow(tr))
  p <- length(xn)
  mtrys <- sort(unique(pmax(1L, c(floor(sqrt(p)), ceiling(p / 3), ceiling(p / 2)))))
  grid <- expand.grid(nodesize = NODESIZE, mtry = mtrys)
  res <- lapply(seq_len(nrow(grid)), function(g) {
    t0 <- proc.time()[["elapsed"]]
    fit <- rfsrc(surv_formula(xn), data = tr[, c(xn, "time", "status")], ntree = if (is.null(NTREE)) setup$rsf_hp$ntree else NTREE,
                 mtry = grid$mtry[g], nodesize = grid$nodesize[g], entry.time = e,
                 seed = -(700000 + 100 * sc + job$rep))
    secs <- proc.time()[["elapsed"]] - t0
    pr <- predict(fit, newdata = Xdf)
    S <- step_to_grid(pr$survival, pr$time.interest, tg)
    out <- data.frame(folder = job$folder, rep = job$rep, fit = job$fit,
                      nodesize = grid$nodesize[g], mtry = grid$mtry[g],
                      mad = mean(abs(S - Strue)), bias = mean(S - Strue), seconds = secs)
    rm(fit, pr); invisible(gc(verbose = FALSE))
    out
  })
  res <- do.call(rbind, res)
  saveRDS(res, job$file)
  cat(format(Sys.time(), "%H:%M:%S"), "done", basename(job$file), "\n")
  NULL
}
if (nrow(jobs)) {
  ## largest scenarios first so the long jobs do not end up last
  jobs <- jobs[order(-match(jobs$folder, folders)), ]
  invisible(mclapply(seq_len(nrow(jobs)), function(j)
    tryCatch(one(j), error = function(e) cat("ERROR", basename(jobs$file[j]), conditionMessage(e), "\n")),
    mc.cores = n_workers, mc.preschedule = FALSE))
}

## ---- summary: best setting per scenario and fit (mean MAD over reps) ----
all <- do.call(rbind, lapply(list.files(out_dir, pattern = "rds$", full.names = TRUE), readRDS))
agg <- aggregate(cbind(mad, bias, seconds) ~ folder + fit + nodesize + mtry, all, mean)
best <- do.call(rbind, lapply(split(agg, list(agg$folder, agg$fit), drop = TRUE),
                              function(x) x[which.min(x$mad), ]))
saveRDS(list(all = all, agg = agg, best = best), file.path(dirname(out_dir), paste0(basename(out_dir), "-summary.rds")))
cat("\nBEST SETTINGS (lowest mean MAD)\n"); print(best[order(best$folder, best$fit), ], row.names = FALSE)
cat("PILOT COMPLETED", format(Sys.time()), "\n")
