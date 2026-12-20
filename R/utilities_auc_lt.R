## Time-dependent AUC for left-truncated, right-censored data
## (Li, 2017, Stat Med 36:1285-1301; Li et al., 2025, arXiv:2509.05693).
## Target: the cumulative/dynamic AUC of the source population,
##   AUC(t) = P(M_i > M_j | T_i <= t < T_j),  marker M = 1 - S(t | x),
## with S the predicted survival from time zero (not conditioned on entry).
## Cases (event by t) get weight 1 / pi(T_i); controls (entered by t and
## still under observation after t) are unweighted. Here
##   pi(t) = P(entered by t and not yet censored at t)
##         = int G_W(t - a) dF_L(a),
## where F_L is the entry distribution of the source population, estimated
## with weight 1 / S_KM(L_i-) on each subject (Wang, 1991; S_KM is the
## delayed-entry Kaplan--Meier of the evaluated subjects), and G_W is the
## Kaplan--Meier of the residual censoring time W = C - L. A subject stopped
## by the administrative cutoff is censored for W, not a W-event.
get.auc.survival.lt <- function(o, subset, cens.model, papply, entry.time,
                                times = NULL, admin.cutoff = Inf) {
  if (!is.numeric(entry.time) || anyNA(entry.time) ||
      any(!is.finite(entry.time)) || any(entry.time < 0)) {
    stop("entry.time must contain finite, non-negative values")
  }
  if (!is.numeric(admin.cutoff) || length(admin.cutoff) != 1L ||
      is.na(admin.cutoff) || admin.cutoff <= 0) {
    stop("admin.cutoff must be a single positive number (Inf if there is none)")
  }
  dat <- .get.survival.performance.data(o, subset = subset)
  if (is.null(dat$eval.yvar)) {
    stop("evaluation outcomes are required to calculate time-dependent AUC.")
  }
  full.yvar <- .surv.get.element(dat$object, "yvar")
  if (length(entry.time) != nrow(full.yvar)) {
    stop("entry.time must have one value per evaluation observation before subsetting")
  }
  if (any(entry.time > full.yvar[, 1], na.rm = TRUE)) {
    stop("entry.time must not exceed observed follow-up for any evaluation subject")
  }
  time <- as.numeric(dat$eval.yvar[, 1])
  status <- as.numeric(dat$eval.yvar[, 2])
  if (any(!is.finite(time)) || anyNA(status) || any(!status %in% c(0, 1))) {
    stop("Left-truncated AUC requires known follow-up times and binary event status")
  }
  entry <- entry.time[dat$subset]
  grid <- dat$time
  if (!is.null(times)) {
    grid <- sort(unique(as.numeric(times)))
    if (!length(grid) || any(!is.finite(grid))) {
      stop("times must contain finite evaluation times")
    }
  }
  if (any(dat$survival < 0 | dat$survival > 1, na.rm = TRUE)) {
    stop("Survival predictions must be between zero and one")
  }
  S <- t(.surv.step.matrix(dat$survival, dat$time, grid, initial = 1))

  ## pi(T_i) for every event.
  pi.fun <- auc.lt.pi(entry, time, status, admin.cutoff)
  events <- which(status == 1)
  pi.event <- pi.fun(time[events])

  auc <- unlist(papply(seq_along(grid), function(k) {
    marker <- 1 - S[k, ]
    use <- time[events] <= grid[k] & pi.event > 0 & is.finite(marker[events])
    case <- events[use]
    control <- which(entry <= grid[k] & time > grid[k] & is.finite(marker))
    if (!length(case) || !length(control)) return(NA_real_)
    auc.lt.pairs(marker[case], 1 / pi.event[use], marker[control])
  }))
  ok <- is.finite(auc)
  iauc <- if (sum(ok) >= 2 && diff(range(grid[ok])) > 0) {
    trapz(grid[ok], auc[ok]) / diff(range(grid[ok]))
  } else {
    NA_real_
  }
  list(auc = data.frame(time = grid, auc = auc), iauc = iauc,
       time = grid, event.info = .surv.event.info(dat$eval.yvar, grid),
       subset = dat$subset, mort = dat$mort, surv.ensb = S, GL = NULL,
       score.type = "Li et al. IPW cumulative/dynamic AUC for left-truncated data",
       pi.event = data.frame(time = time[events], pi = pi.event))
}

## Delayed-entry Kaplan--Meier: risk set at t is #(entry <= t <= time).
auc.lt.km <- function(entry, time, event) {
  et <- sort(unique(time[event == 1]))
  if (!length(et)) return(list(time = numeric(0), surv = numeric(0)))
  Y <- findInterval(et, sort(entry)) - findInterval(et, sort(time), left.open = TRUE)
  d <- tabulate(match(time[event == 1], et), length(et))
  list(time = et, surv = cumprod(ifelse(Y > 0, 1 - d / Y, 1)))
}
auc.lt.km.at <- function(km, t, left = FALSE) {
  c(1, km$surv)[findInterval(t, km$time, left.open = left) + 1L]
}

## pi(t) = P(entered by t and not yet censored at t), as a function of t.
auc.lt.pi <- function(entry, time, status, admin.cutoff = Inf) {
  s.entry <- auc.lt.km.at(auc.lt.km(entry, time, status), entry, left = TRUE)
  if (any(s.entry <= 0)) {
    stop("The delayed-entry Kaplan--Meier is zero before some entry time; the entry distribution cannot be estimated")
  }
  w <- 1 / s.entry
  w.event <- as.integer(status == 0 & time < admin.cutoff - 1e-8)
  Gw <- auc.lt.km(rep(0, length(time)), time - entry, w.event)
  function(t) vapply(t, function(tt) {
    a <- entry <= tt
    sum(w[a] * auc.lt.km.at(Gw, tt - entry[a], left = TRUE))
  }, numeric(1)) / sum(w)
}

## Weighted Mann--Whitney share of (case, control) pairs in which the case
## has the higher marker; ties count one half. Sorted, not quadratic.
auc.lt.pairs <- function(m.case, w.case, m.control) {
  mc <- sort(m.control)
  le <- findInterval(m.case, mc)
  lt <- findInterval(m.case, mc, left.open = TRUE)
  sum(w.case * (lt + 0.5 * (le - lt))) / (sum(w.case) * length(mc))
}
