## Population concordance for left-truncated data (Hartman et al. 2023,
## Eq. 7): entry-restricted pairs weighted by 1 / pi(T_i)^2.
library(randomForestSRC)
options(rf.cores = 1)
same <- function(x, y) isTRUE(all.equal(unname(x), unname(y), tolerance = 1e-12))
expect.error <- function(expr, pattern) {
  msg <- tryCatch({ expr; NULL }, error = conditionMessage)
  stopifnot(!is.null(msg), grepl(pattern, msg))
}

## 1. Worked by hand. Events at 2, 3, 4; entries 0, 1, 2.5; no censoring.
## pi(2) = 1/2 and pi(3) = 1 (see tests/entry-time-auc.R for the derivation).
## Pairs: (1, 2) at T = 2 (subject 3 had not entered yet), weight 1/pi(2)^2 = 4;
## (2, 3) at T = 3, weight 1. Risk 5, 1, 3: the first pair is concordant, the
## second is not. Weighted C = 4/5 (error 0.2); unweighted C^LT = 1/2.
time <- c(2, 3, 4); status <- c(1, 1, 1); entry <- c(0, 1, 2.5); risk <- c(5, 1, 3)
stopifnot(same(get.cindex(time, status, risk, entry = entry, population = TRUE), 0.2),
          same(get.cindex(time, status, risk, entry = entry), 0.5))

## 2. No truncation and no censoring: every weight is one, so the score is
## Harrell's concordance (no tied times here).
set.seed(5)
time <- sample(1:200, 60) / 10; risk <- rnorm(60) - time / 5
stopifnot(same(get.cindex(time, rep(1, 60), risk, entry = rep(0, 60), population = TRUE),
               get.cindex(time, rep(1, 60), risk)))

## 3. Independent reference: survival::survfit for pi, explicit pairs, ties in
## the risk score, censoring, a window and an administrative cutoff.
reference <- function(time, status, entry, risk, window = c(-Inf, Inf), cutoff = Inf) {
  km.left <- function(fit, t) vapply(t, function(tt) {
    i <- which(fit$time < tt); if (length(i)) fit$surv[max(i)] else 1 }, numeric(1))
  fL <- survival::survfit(survival::Surv(entry, time, status) ~ 1)
  w <- 1 / km.left(fL, entry)
  wev <- as.integer(status == 0 & time < cutoff - 1e-8)
  fW <- survival::survfit(survival::Surv(time - entry, wev) ~ 1)
  pi <- function(t) sum(w[entry <= t] * km.left(fW, t - entry[entry <= t])) / sum(w)
  num <- den <- 0
  for (i in which(status == 1 & time > window[1] & time < window[2])) {
    p <- pi(time[i]); if (p <= 0) next
    for (j in which(time > time[i] & entry <= time[i])) {
      num <- num + ((risk[i] > risk[j]) + 0.5 * (risk[i] == risk[j])) / p^2
      den <- den + 1 / p^2
    }
  }
  1 - num / den
}
set.seed(72)
for (iteration in 1:8) {
  n <- 50L
  time <- round(runif(n, .6, 6), 1)
  status <- rbinom(n, 1, .7)
  entry <- runif(n, 0, pmin(time, 5) - .05)
  risk <- sample(1:6, n, replace = TRUE)
  cutoff <- if (iteration %% 2) Inf else 5
  if (is.finite(cutoff)) { status[time > cutoff] <- 0; time <- pmin(time, cutoff) }
  window <- if (iteration > 4) c(1, 4.5) else NULL
  got <- get.cindex(time, status, risk, entry = entry, population = TRUE,
                    admin.cutoff = cutoff, window = window)
  want <- reference(time, status, entry, risk,
                    if (is.null(window)) c(-Inf, Inf) else window, cutoff)
  stopifnot(same(got, want))
}

## A missing prediction leaves that subject out of the pairs only.
risk.na <- risk; risk.na[3] <- NA
stopifnot(is.finite(get.cindex(time, status, risk.na, entry = entry, population = TRUE)))

## 4. A real delayed-entry forest, scored with its OOB predictions.
set.seed(29)
n <- 80L
time <- runif(n, 1, 10)
status <- rep(c(0, 1, 1, 1), length.out = n)
entry <- runif(n, 0, pmin(2, .8 * time))
data <- data.frame(time = time, status = status, x = rnorm(n))
fit <- rfsrc(Surv(time, status) ~ x, data, entry.time = entry, ntree = 30, perf.type = "none")
got <- get.cindex(fit$yvar[, 1], fit$yvar[, 2], fit$predicted.oob, entry = entry, population = TRUE)
stopifnot(same(got, reference(time, status, entry, fit$predicted.oob)))

## 5. Input checks; the default (population = FALSE) is unchanged.
expect.error(get.cindex(time, status, fit$predicted.oob, population = TRUE), "requires entry")
expect.error(get.cindex(time, status, fit$predicted.oob, entry = entry, population = TRUE,
                        weight = rep(1, n)), "own weights")
expect.error(get.cindex(time, status, fit$predicted.oob, entry = entry, population = TRUE,
                        window = c(3, 1)), "window")
expect.error(get.cindex(time, status, fit$predicted.oob, entry = entry, population = NA),
             "TRUE or FALSE")
stopifnot(same(get.cindex(time, status, fit$predicted.oob, entry = entry, population = FALSE),
               get.cindex(time, status, fit$predicted.oob, entry = entry)))
