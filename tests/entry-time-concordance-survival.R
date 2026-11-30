## Cross-check delayed-entry concordance against survival::concordance.
## Continuous times and scores, so the two packages' tie conventions and the
## inclusive (L <= t) versus strict (L < t) entry boundary cannot differ.
library(randomForestSRC)
library(survival)
options(rf.cores = 1)
set.seed(20261125)
for (n in c(200L, 1500L)) {
  entry  <- runif(n, 0, 2)
  time   <- entry + rexp(n, 0.5)
  status <- rbinom(n, 1, 0.7)
  risk   <- rnorm(n) - 0.3 * time
  ours   <- 1 - get.cindex(time, status, risk, entry = entry)
  ref    <- concordance(Surv(entry, time, status) ~ risk, reverse = TRUE)$concordance
  stopifnot(isTRUE(all.equal(ours, unname(ref), tolerance = 1e-12)))
  ## Without entry times both reduce to Harrell's concordance.
  ours0 <- 1 - get.cindex(time, status, risk)
  ref0  <- concordance(Surv(time, status) ~ risk, reverse = TRUE)$concordance
  stopifnot(isTRUE(all.equal(ours0, unname(ref0), tolerance = 1e-12)))
}
cat("entry-time concordance matches survival::concordance\n")
