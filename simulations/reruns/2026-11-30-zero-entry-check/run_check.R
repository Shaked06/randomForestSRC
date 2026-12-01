## Zero-entry check: entry.time = 0 must reproduce the fit without entry times.
## 200 replications spread over the six scenarios; same package build as the
## 2026-11-25-review1 run. Seeds 900000 + global replication id.
args <- commandArgs(TRUE); run <- args[1]; out_dir <- args[2]
.libPaths(c(file.path(run, "library"), .libPaths()))
suppressMessages({ source(file.path(run, "source/_common/sim_engine.R")); library(parallel) })
folders <- list.files(file.path(run, "source"), pattern = "^0")
n_per <- c(34, 34, 33, 33, 33, 33)
jobs <- do.call(rbind, lapply(seq_along(folders), function(k)
  data.frame(folder = folders[k], rep = seq_len(n_per[k]))))
jobs$id <- seq_len(nrow(jobs))
one <- function(j) {
  folder <- jobs$folder[j]
  env <- new.env(); sys.source(file.path(run, "source", folder, "dgp.R"), envir = env)
  sim <- env$sim; setup <- readRDS(file.path(run, "source", folder, "setup.rds"))
  hp <- setup$rsf_hp; tg <- setup$time_grid
  set.seed(900000 + jobs$id[j])
  tr <- sim$draw_train(setup); xn <- setdiff(names(tr), c("entry", "time", "status"))
  d <- tr[, c(xn, "time", "status")]; zero <- rep(0, nrow(d))
  Xte <- sim$draw_test(setup, 2000L); colnames(Xte) <- xn; Xdf <- as.data.frame(Xte)
  seed <- -(900000 + jobs$id[j])
  rs  <- rfsrc(surv_formula(xn), data = d, ntree = hp$ntree, mtry = hp$mtry, nodesize = hp$nodesize, seed = seed)
  rz  <- rfsrc(surv_formula(xn), data = d, ntree = hp$ntree, mtry = hp$mtry, nodesize = hp$nodesize, seed = seed, entry.time = zero)
  ps <- predict(rs, newdata = Xdf); pz <- predict(rz, newdata = Xdf)
  cs <- coxph(surv_formula(xn), data = d)
  dz <- d; dz$.entry <- zero
  cz <- coxph(surv_formula(xn, "Surv(.entry, time, status)"), data = dz)
  data.frame(folder, rep = jobs$rep[j], id = jobs$id[j],
    rsf_surv = max(abs(ps$survival - pz$survival)),
    rsf_oob  = max(abs(rs$survival.oob - rz$survival.oob)),
    rsf_err  = max(abs(rs$err.rate - rz$err.rate), na.rm = TRUE),
    cox_surv = max(abs(cox_survival_matrix(cs, Xte, tg) - cox_survival_matrix(cz, Xte, tg))),
    cox_coef = max(abs(coef(cs) - coef(cz))))
}
res <- mclapply(seq_len(nrow(jobs)), function(j) tryCatch(one(j), error = function(e)
  data.frame(folder = jobs$folder[j], rep = jobs$rep[j], id = j, rsf_surv = NA, rsf_oob = NA,
             rsf_err = NA, cox_surv = NA, cox_coef = NA, error = conditionMessage(e))),
  mc.cores = 4, mc.preschedule = FALSE)
res <- do.call(rbind, lapply(res, function(r) { if (is.null(r$error)) r$error <- NA; r }))
saveRDS(res, file.path(out_dir, "zero-entry-check.rds"))
cat("replications:", nrow(res), " errors:", sum(!is.na(res$error)), "\n")
print(aggregate(cbind(rsf_surv, rsf_oob, rsf_err, cox_surv, cox_coef) ~ folder, res, max))
cat("overall max: RSF", max(res[, c("rsf_surv","rsf_oob","rsf_err")], na.rm = TRUE),
    " Cox", max(res[, c("cox_surv","cox_coef")], na.rm = TRUE), "\n")
