## Left-truncated time-dependent AUC (Li, 2017; Li et al., 2025):
## cases weighted 1/pi(T_i), controls entered and still followed, marker
## 1 - S(t|x) from time zero.
library(randomForestSRC)
options(rf.cores = 1)

auc.object <- function(time, status, S, grid, x = seq_along(time)) {
  mortality <- rowSums(1 - S)
  o <- list(family = "surv", yvar = cbind(time, status),
            predicted = mortality, predicted.oob = mortality,
            survival.oob = S, time.interest = grid,
            forest = list(yvar = cbind(time, status), xvar = data.frame(x = x)),
            xvar = data.frame(x = x), imputed.indv = NULL)
  class(o) <- c("rfsrc", "grow", "surv")
  o
}
same <- function(x, y) isTRUE(all.equal(unname(x), unname(y), tolerance = 1e-12))
expect.error <- function(expr, pattern) {
  msg <- tryCatch({ expr; NULL }, error = conditionMessage)
  stopifnot(!is.null(msg), grepl(pattern, msg))
}

## 1. Worked by hand. Events at 2, 3, 4; entries 0, 1, 2.5; no censoring.
## Delayed-entry KM: at 2 the risk set is {1, 2} -> 1/2; at 3 it is {2, 3}
## -> 1/4. Subject 3 entered at 2.5, where KM(2.5-) = 1/2, so its weight in
## the entry distribution is 2 and the others have weight 1. With no
## censoring, pi(t) is the weighted share entered by t:
## pi(2) = 2/4 = 1/2 and pi(3) = 1. At t = 3 the cases are subjects 1
## (weight 1/pi(2) = 2) and 2 (weight 1); the control is subject 3.
## Markers 1 - S(3): .8, .5, .6. Subject 1 outranks the control, subject
## 2 does not: AUC(3) = 2 / (2 + 1) = 2/3 (unweighted it would be 1/2).
time <- c(2, 3, 4); status <- c(1, 1, 1); entry <- c(0, 1, 2.5)
S <- rbind(c(.9, .5, .2, .1), c(.9, .7, .5, .3), c(.9, .6, .4, .2))
o <- auc.object(time, status, S, 1:4)
a <- get.auc.survival(o, entry.time = entry)
stopifnot(same(a$auc$auc[3], 2/3), same(a$pi.event$pi, c(1/2, 1, 1)))

## 2. No truncation and no censoring: every weight is one, so the score is
## the plain share of correctly ordered (case, control) pairs, and it
## equals the package's ordinary AUC. Missing predictions are skipped.
o <- auc.object(1:4, rep(1, 4), rbind(c(.4,.3,.2), c(.6,.5,.3),
                                    c(.8,.6,.4), c(NA,NA,NA)), 1:3)
a <- get.auc.survival(o, entry.time = rep(0, 4))
stopifnot(same(a$auc, get.auc.survival(o)$auc))

## A subject who has not entered by t cannot be a control.
o <- auc.object(c(1, 3, 4), rep(1, 3), rbind(c(.5, .5), c(.5, .5), c(.9, .9)), c(1, 2))
a <- get.auc.survival(o, entry.time = c(0, 0, 3))
stopifnot(same(a$auc$auc, c(.5, .5)))

## 3. Independent reference built on survival::survfit, explicit pair
## matrices, ties, censoring and an administrative cutoff.
reference <- function(time, status, entry, S, grid, cutoff = Inf) {
  km.left <- function(fit, t) vapply(t, function(tt) {
    i <- which(fit$time < tt); if (length(i)) fit$surv[max(i)] else 1 }, numeric(1))
  fL <- survival::survfit(survival::Surv(entry, time, status) ~ 1)
  w <- 1 / km.left(fL, entry)
  wev <- as.integer(status == 0 & time < cutoff - 1e-8)
  fW <- survival::survfit(survival::Surv(time - entry, wev) ~ 1)
  pi <- function(t) sum(w[entry <= t] * km.left(fW, t - entry[entry <= t])) / sum(w)
  vapply(seq_along(grid), function(k) {
    marker <- 1 - S[, k]
    case <- which(status == 1 & time <= grid[k] & is.finite(marker))
    control <- which(entry <= grid[k] & time > grid[k] & is.finite(marker))
    if (!length(case) || !length(control)) return(NA_real_)
    wc <- 1 / vapply(time[case], pi, numeric(1))
    credit <- outer(marker[case], marker[control], function(x, y) (x > y) + .5 * (x == y))
    sum(wc * credit) / (sum(wc) * length(control))
  }, numeric(1))
}
set.seed(72)
for (iteration in 1:8) {
  n <- 40L
  time <- round(runif(n, .6, 6), 1)
  status <- rbinom(n, 1, .7)
  entry <- runif(n, 0, pmin(time, 5) - .05)
  grid <- seq(.5, 6, .5)
  S <- exp(-outer(sample(c(.1, .2, .3), n, replace = TRUE), grid))
  cutoff <- if (iteration %% 2) Inf else 5
  if (is.finite(cutoff)) { status[time > cutoff] <- 0; time <- pmin(time, cutoff) }
  o <- auc.object(time, status, S, grid)
  a <- get.auc.survival(o, entry.time = entry, admin.cutoff = cutoff)
  stopifnot(same(a$auc$auc, reference(time, status, entry, S, grid, cutoff)))
}

## The administrative cutoff matters: treating cutoff stops as censoring
## events changes pi and therefore the score.
a.inf <- get.auc.survival(o, entry.time = entry)
stopifnot(!same(a$auc$auc, a.inf$auc$auc))

## 4. A real delayed-entry forest, scored with its OOB curves; the order of
## the subset does not matter.
set.seed(29)
n <- 80L
time <- runif(n, 1, 10)
status <- rep(c(0, 1, 1, 1), length.out = n)
entry <- runif(n, 0, pmin(2, .8 * time))
data <- data.frame(time = time, status = status, x = rnorm(n))
fit <- rfsrc(Surv(time, status) ~ x, data, entry.time = entry,
             ntree = 30, ntime = 8, perf.type = "none")
a <- get.auc.survival(fit, entry.time = entry)
stopifnot(any(is.finite(a$auc$auc)),
          same(a$auc$auc, reference(time, status, entry, fit$survival.oob, fit$time.interest)))
canonical <- get.auct.survival(fit, entry.time = entry)
stopifnot(same(canonical$auct.score$auct, a$auc$auc))
permuted <- get.auc.survival(fit, subset = n:1, entry.time = entry)
stopifnot(same(permuted$auc, a$auc))

## 5. Input checks.
expect.error(get.auc.survival(fit, entry.time = entry, admin.cutoff = 0), "admin.cutoff")
expect.error(get.auc.survival(fit, entry.time = -entry), "non-negative")
expect.error(get.auct.survival(fit, entry.time = entry, conf.int = TRUE), "not implemented")
