## Fit the same ordinary (no entry time) data with upstream randomForestSRC
## and with the left-truncation fork; save the outputs for comparison.
## Usage: Rscript upstream-vs-fork.R <library> <data.rds> <out.rds>
args <- commandArgs(TRUE)
.libPaths(c(args[1], .libPaths()))
suppressPackageStartupMessages(library(randomForestSRC))
options(rf.cores = 1)
dat <- readRDS(args[2])
out <- list()
for (sc in names(dat)) {
  d <- dat[[sc]]
  fit <- rfsrc(Surv(time, status) ~ ., data = d$train, ntree = 200, mtry = 3,
               nodesize = 6, seed = -11)
  pr <- predict(fit, newdata = d$test)
  out[[sc]] <- list(version = as.character(packageVersion("randomForestSRC")),
    survival = fit$survival, survival.oob = fit$survival.oob,
    chf = fit$chf, chf.oob = fit$chf.oob,
    predicted = fit$predicted, predicted.oob = fit$predicted.oob,
    err.rate = fit$err.rate, test.survival = pr$survival, test.predicted = pr$predicted)
}
saveRDS(out, args[3])
