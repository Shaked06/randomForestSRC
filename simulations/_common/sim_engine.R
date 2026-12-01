## =====================================================================
##  Shared simulation engine
## =====================================================================
##  Dataset-independent machinery for the two-phase left-truncation
##  experiments. Every simulation folder reports in the same format by
##  sourcing this file and supplying its own DGP.
##
##  What a simulation folder must provide (see <sim>/dgp.R):
##
##    sim$name                       character
##    sim$draw_train(setup)          -> data.frame with x-columns plus
##                                      `entry`, `time`, `status`
##    sim$draw_test(setup, m)        -> numeric matrix of covariates drawn
##                                      from the POPULATION distribution
##                                      (not the retained one)
##    sim$draw_test_time(Xtest, setup) -> true event times T for those
##                                      covariates (no truncation, no
##                                      censoring), for version-B scores
##    sim$truth(Xtest, tgrid, setup) -> m x M matrix of true S(t|x), or
##                                      NULL when no analytic truth exists
##
##  Everything below is common to all simulations.
## =====================================================================

suppressPackageStartupMessages({
  library(survival)
  library(randomForestSRC)
  library(parallel)
})

## Fingerprint the installed implementation, not the source checkout or
## version alone. A development reinstall can change R code or native code
## without changing the version. Restart R after reinstalling a package.
simulation_package_provenance <- function(packages = c("randomForestSRC", "survival")) {
  info <- lapply(packages, function(package) {
    path <- normalizePath(getNamespaceInfo(asNamespace(package), "path"), mustWork = TRUE)
    files <- sort(unique(c(file.path(path, c("DESCRIPTION", "NAMESPACE")),
                           list.files(file.path(path, "R"), full.names = TRUE,
                                      recursive = TRUE, all.files = TRUE),
                           list.files(file.path(path, "libs"), full.names = TRUE,
                                      recursive = TRUE, all.files = TRUE))))
    hashes <- tools::md5sum(files)
    if (anyNA(hashes)) stop("Cannot fingerprint installed package: ", package)
    names(hashes) <- substring(files, nchar(path) + 2L)
    list(version = unname(read.dcf(file.path(path, "DESCRIPTION"), "Version")[1, 1]),
         path = path, files = hashes)
  })
  names(info) <- packages
  list(schema = 1L, R = R.version.string, platform = R.version$platform,
       packages = info)
}


## ---------------------------------------------------------------------
##  1. Estimators -> S-hat on the shared grid  (m x M)
## ---------------------------------------------------------------------
##  Both estimators are step functions on their own event times, so
##  findInterval maps them onto the common grid. This keeps every arm and
##  the truth on an identical time axis.

## The formula is built here but must resolve `data = ...` in the caller's
## frame: coxph evaluates its model.frame call inside environment(formula),
## which would otherwise be this function's own (empty) frame.
surv_formula <- function(xn, lhs = "Surv(time, status)") {
  f <- as.formula(paste(lhs, "~", paste(xn, collapse = " + ")))
  environment(f) <- parent.frame()
  f
}

cox_survival_matrix <- function(fit, Xtest, tgrid) {
  bh  <- survival::basehaz(fit, centered = FALSE)   # uncentered cumulative hazard
  idx <- findInterval(tgrid, bh$time)
  ## Prepend the pre-follow-up hazard instead of indexing with zero: R drops
  ## zero indices, which shortens and recycles the lookup inside ifelse().
  H0  <- c(0, bh$hazard)[idx + 1L]
  b   <- coef(fit)
  lp  <- as.vector(Xtest[, names(b), drop = FALSE] %*% b)
  exp(-outer(exp(lp), H0))
}

## Both estimators' native output is a step function on their own event
## times; this maps any such (survival matrix, event-time vector) pair onto
## the shared grid. Factored out so the same mapping serves a fresh
## prediction (rsf_survival_matrix, below) and an already-computed OOB
## curve pulled straight off a fitted forest (see C-index section).
step_to_grid <- function(surv_mat, time_interest, tgrid) {
  idx <- findInterval(tgrid, time_interest)
  out <- matrix(1, nrow = nrow(surv_mat), ncol = length(tgrid))  # S=1 pre-t1
  nz  <- idx > 0
  if (any(nz)) out[, nz] <- surv_mat[, idx[nz], drop = FALSE]
  out
}

## A test subject is dropped down the trees on covariates alone, so
## prediction needs no entry times and this serves both forest arms.
rsf_survival_matrix <- function(fit, Xtest_df, tgrid) {
  rsf_predict(fit, Xtest_df, tgrid)$S
}

## Survival on the grid plus the package's ensemble mortality.
rsf_predict <- function(fit, Xtest_df, tgrid) {
  pr <- predict(fit, newdata = Xtest_df)
  list(S = step_to_grid(pr$survival, pr$time.interest, tgrid), M = pr$predicted)
}


## ---------------------------------------------------------------------
##  2. Scoring (pluggable)
## ---------------------------------------------------------------------
##  A scorer reports error at each grid point; the headline figure is the
##  mean of that curve, so the summary number and the curve can never
##  disagree. Datasets without an analytic truth can supply a different
##  scorer with the same two fields.

scorer_mad_vs_truth <- list(
  label   = "MAD vs true S",
  by_time = function(Shat, ctx) colMeans(abs(Shat - ctx$Strue))
)

score_arm <- function(Shat, ctx, scorer) {
  v <- scorer$by_time(Shat, ctx)
  list(by_time = v, overall = mean(v))
}


## ---------------------------------------------------------------------
##  2b. Risk score
## ---------------------------------------------------------------------
##  Concordance ranks subjects by the package's ensemble mortality: the sum
##  of the cumulative hazard over the time grid (Ishwaran et al. 2008, and
##  what rfsrc itself reports as `predicted` / `predicted.oob`). For Cox the
##  same construction is used; it orders subjects exactly as the linear
##  predictor does. Earlier runs used sum(1 - S) instead; that score is
##  still computed for version A as `cindex_A_surv`, for comparison only.

cox_mortality <- function(fit, X, tgrid) {
  bh <- survival::basehaz(fit, centered = FALSE)
  H0 <- c(0, bh$hazard)[findInterval(tgrid, bh$time) + 1L]
  b  <- coef(fit)
  lp <- as.vector(X[, names(b), drop = FALSE] %*% b)
  exp(lp) * sum(H0)
}

surv_risk_score <- function(Shat) rowSums(1 - Shat)


## ---------------------------------------------------------------------
##  2c. Small survival helpers
## ---------------------------------------------------------------------

## Delayed-entry Kaplan--Meier. Risk set at t: #(entry <= t <= time).
km_lt <- function(entry, time, event) {
  et <- sort(unique(time[event == 1]))
  if (!length(et)) return(list(time = numeric(0), surv = numeric(0)))
  Y <- findInterval(et, sort(entry)) - findInterval(et, sort(time), left.open = TRUE)
  d <- tabulate(match(time[event == 1], et), length(et))
  list(time = et, surv = cumprod(ifelse(Y > 0, 1 - d / Y, 1)))
}

## Step function value at t; left = TRUE gives the left limit S(t-).
km_at <- function(km, t, left = FALSE) {
  c(1, km$surv)[findInterval(t, km$time, left.open = left) + 1L]
}

trapz_mean <- function(x, y) {
  ok <- is.finite(y)
  if (sum(ok) < 2 || diff(range(x[ok])) <= 0) return(NA_real_)
  x <- x[ok]; y <- y[ok]
  sum(diff(x) * (head(y, -1) + tail(y, -1)) / 2) / diff(range(x))
}

trapz_int <- function(x, y) {
  if (anyNA(y)) return(NA_real_)
  sum(diff(x) * (head(y, -1) + tail(y, -1)) / 2)
}

## Weighted Mann--Whitney: share of (case, control) weight in which the
## case has the LOWER predicted survival, half credit for ties.
weighted_mw <- function(s_case, w_case, s_ctrl, w_ctrl = rep(1, length(s_ctrl))) {
  if (!length(s_case) || !length(s_ctrl)) return(NA_real_)
  o  <- order(s_ctrl); sc <- s_ctrl[o]
  cw <- c(0, cumsum(w_ctrl[o])); tot <- cw[length(cw)]
  le <- cw[1L + findInterval(s_case, sc)]                    # controls <= case
  lt <- cw[1L + findInterval(s_case, sc, left.open = TRUE)]  # controls <  case
  sum(w_case * ((tot - le) + 0.5 * (le - lt))) / (sum(w_case) * tot)
}


## ---------------------------------------------------------------------
##  2d. Version A: entered cohort (training sample, delayed-entry rules)
## ---------------------------------------------------------------------
##  Each arm's own-data curve: RSF OOB, Cox in-sample. Every arm is scored
##  against the SAME real entry vector, whether or not its fit used it, so
##  the only thing that differs between phases is the fit.
##
##  get.brier.survival() and get.auc.survival() only accept rfsrc objects,
##  so each arm's survival matrix is wrapped in a minimal shim.
##  cens.model = "km" because cens.model = "rfsrc" is not deterministic.

rfsrc_shim <- function(Shat_own, mort, tg, time, status) {
  o <- list(
    family        = "surv",
    yvar          = cbind(time, status),
    predicted     = mort,
    predicted.oob = mort,
    survival.oob  = Shat_own,
    time.interest = tg,
    forest        = list(yvar = cbind(time, status),
                         xvar = data.frame(.dummy = rep(0, length(time)))),
    imputed.indv  = NULL
  )
  class(o) <- c("rfsrc", "grow", "surv")
  o
}

brier_A <- function(Shat_own, mort, tg, time, status, entry) {
  b <- get.brier.survival(rfsrc_shim(Shat_own, mort, tg, time, status),
                          cens.model = "km", entry.time = entry)
  stopifnot(nrow(b$brier.score) == length(tg))
  list(overall = b$crps, by_time = b$brier.score$brier.score)
}

auc_A <- function(Shat_own, mort, tg, time, status, entry) {
  a <- get.auc.survival(rfsrc_shim(Shat_own, mort, tg, time, status),
                        cens.model = "km", entry.time = entry)
  stopifnot(length(a$auc$auc) == length(tg))
  list(overall = 1 - a$iauc, by_time = 1 - a$auc$auc)
}

## Calibration: Q groups by predicted S(t*|x); compare the mean prediction
## with the observed survival in the group. `observed(g)` returns the
## observed survival at t* for the subjects in index set g.
calibration_error <- function(s_star, observed, Q = 10L) {
  grp <- ceiling(rank(s_star, ties.method = "first") * Q / length(s_star))
  p <- o <- numeric(Q); size <- integer(Q)
  for (q in seq_len(Q)) {
    g <- which(grp == q)
    p[q] <- mean(s_star[g]); o[q] <- observed(g); size[q] <- length(g)
  }
  list(ce = sum(size / length(s_star) * abs(p - o)), predicted = p, observed = o)
}

calibration_A <- function(s_star, t_star, time, status, entry) {
  calibration_error(s_star, function(g) km_at(km_lt(entry[g], time[g], status[g]), t_star))
}


## ---------------------------------------------------------------------
##  2e. Version B: time zero (new untruncated, uncensored test sample)
## ---------------------------------------------------------------------

## Plain concordance error over all pairs with T_i < T_j, optionally only
## pairs whose earlier time lies in (lo, hi). Mmat: one column per arm.
cindex_B <- function(Tt, Mmat, lo = -Inf, hi = Inf) {
  num <- numeric(ncol(Mmat)); den <- 0
  for (i in which(Tt > lo & Tt < hi)) {
    j <- Tt > Tt[i]; nj <- sum(j)
    if (!nj) next
    Mj <- Mmat[j, , drop = FALSE]; Mi <- rep(Mmat[i, ], each = nj)
    num <- num + colSums(Mi > Mj) + 0.5 * colSums(Mi == Mj)
    den <- den + nj
  }
  setNames(1 - num / den, colnames(Mmat))
}

brier_B <- function(Shat, Tt, tg) {
  bs <- colMeans((outer(Tt, tg, ">") - Shat)^2)
  list(overall = trapz_int(tg, bs), by_time = bs)
}

auc_B_curve <- function(Shat, Tt, tg) {
  vapply(seq_along(tg), function(k) {
    case <- Tt <= tg[k]; ctrl <- !case
    weighted_mw(Shat[case, k], rep(1, sum(case)), Shat[ctrl, k])
  }, numeric(1))
}

calibration_B <- function(s_star, t_star, Tt) {
  calibration_error(s_star, function(g) mean(Tt[g] > t_star))
}


## ---------------------------------------------------------------------
##  2f. Version C: source population from truncated data (IPW)
## ---------------------------------------------------------------------
##  Hartman, Kim, He & Kalbfleisch (2023, Biometrics) for concordance and
##  Li et al. (2025, arXiv 2509.05693) for AUC. Censoring is entry plus a
##  residual time W; entry is independent of (T, X).
##
##  pi(t) = P(entered by t and not yet censored at t)
##        = int G_W(t - a) dF_L(a),
##  with F_L from Wang (1991): weight 1/S_KM(L_i-) on each subject, S_KM the
##  delayed-entry KM of all subjects; G_W the KM of the residual censoring
##  time. A subject stopped by the administrative cutoff tau is censored
##  for W, not a W-event: for t < tau, P(C >= t) does not involve tau.

pi_hat_fun <- function(entry, time, status, tau = Inf) {
  w   <- 1 / km_at(km_lt(entry, time, status), entry, left = TRUE)
  wev <- as.integer(status == 0 & time < tau - 1e-8)
  Gw  <- km_lt(rep(0, length(time)), time - entry, wev)
  function(t) vapply(t, function(tt) {
    a <- entry <= tt
    sum(w[a] * km_at(Gw, tt - entry[a], left = TRUE))
  }, numeric(1)) / sum(w)
}

## C^C error. Pairs: i has an event in (lo, hi), j still followed after
## T_i and already entered; weight pi(T_i)^-2.
cindex_C <- function(time, status, entry, Mmat, pi_ev, lo, hi) {
  ev  <- which(status == 1)
  num <- numeric(ncol(Mmat)); den <- 0
  for (k in which(time[ev] > lo & time[ev] < hi)) {
    i <- ev[k]
    j <- time > time[i] & entry <= time[i]; nj <- sum(j)
    if (!nj || !(pi_ev[k] > 0)) next
    w  <- pi_ev[k]^-2
    Mj <- Mmat[j, , drop = FALSE]; Mi <- rep(Mmat[i, ], each = nj)
    num <- num + w * (colSums(Mi > Mj) + 0.5 * colSums(Mi == Mj))
    den <- den + w * nj
  }
  setNames(1 - num / den, colnames(Mmat))
}

## AUC^C(t): cases (event by t) weighted 1/pi(T_i); controls are subjects
## under observation at t, unweighted. Marker: S(t|x) from time zero.
auc_C_curve <- function(Shat_own, time, status, entry, pi_ev, tg) {
  ev <- which(status == 1)
  vapply(seq_along(tg), function(k) {
    c_ok <- time[ev] <= tg[k] & pi_ev > 0
    case <- ev[c_ok]
    ctrl <- entry <= tg[k] & time > tg[k]
    weighted_mw(Shat_own[case, k], 1 / pi_ev[c_ok], Shat_own[ctrl, k])
  }, numeric(1))
}


## ---------------------------------------------------------------------
##  3. Arms
## ---------------------------------------------------------------------
##  Four arms in two families. Within a family the two arms differ only in
##  whether the entry vector is used. The phase supplies that vector:
##  zeros in phase 1, observed entry times in phase 2. The standard arms
##  ignore it entirely.
##
##  Display names for these arms live in sim_report.R, so wording can be
##  changed without invalidating a cached run.
##
##  `d` never contains the entry column, so the standard arms cannot see
##  entry information even accidentally, and it can never drift onto the
##  right-hand side as a predictor.

build_arms <- function(hp) {
  force(hp)
  list(
    cox_std = list(
      fit  = function(d, entry, xn, seed) coxph(surv_formula(xn), data = d),
      pred = function(fit, Xtest, Xtest_df, tg)
        list(S = cox_survival_matrix(fit, Xtest, tg), M = cox_mortality(fit, Xtest, tg))
    ),
    cox_lt = list(
      fit  = function(d, entry, xn, seed) {
        dd <- d
        dd$.entry <- entry
        coxph(surv_formula(xn, "Surv(.entry, time, status)"), data = dd)
      },
      pred = function(fit, Xtest, Xtest_df, tg)
        list(S = cox_survival_matrix(fit, Xtest, tg), M = cox_mortality(fit, Xtest, tg))
    ),
    rsf_std = list(
      fit  = function(d, entry, xn, seed) {
        rfsrc(surv_formula(xn), data = d, ntree = hp$ntree, mtry = hp$mtry,
              nodesize = hp$nodesize, seed = seed)
      },
      pred = function(fit, Xtest, Xtest_df, tg) rsf_predict(fit, Xtest_df, tg)
    ),
    rsf_lt = list(
      fit  = function(d, entry, xn, seed) {
        rfsrc(surv_formula(xn), data = d, ntree = hp$ntree, mtry = hp$mtry,
              nodesize = hp$nodesize, seed = seed, entry.time = entry)
      },
      pred = function(fit, Xtest, Xtest_df, tg) rsf_predict(fit, Xtest_df, tg)
    )
  )
}

ARM_KEYS <- c("p1_cox_std", "p1_cox_lt", "p1_rsf_std", "p1_rsf_lt",
              "p2_cox_std", "p2_cox_lt", "p2_rsf_std", "p2_rsf_lt")


## ---------------------------------------------------------------------
##  4. One replication -> both phases on one sample
## ---------------------------------------------------------------------
##  Phase 1 gives every arm a zero entry vector; phase 2 gives the
##  left-truncation arms the observed entry times. Identical rows, identical
##  seed, identical hyperparameters throughout.
##
##  The standard arms do not depend on the entry vector, so in principle
##  they need fitting only once and can be carried into both phases
##  unchanged.
##
##  `noop` records how far apart each left-truncation arm sits from its
##  standard counterpart in phase 1. Both should be zero: the
##  counting-process Cox with entry 0 has the same risk sets as the
##  standard fit, and entry.time = 0 is documented to reproduce the
##  standard forest bit-for-bit. This has now been re-checked on every
##  replication of every simulation run to date (160 replications across
##  six different DGPs) -- Cox agrees to ~1e-14 (floating-point noise) and
##  RSF agrees exactly (0) every single time. With `verify_noop = FALSE`
##  (the default), the experiment trusts that guarantee instead of
##  re-proving it: the standard arms are not independently fitted at all,
##  their phase-1 (zero-entry) LT fit is reused in their place, and `noop`
##  is reported as NA. This cuts RSF fits per replication from 3 to 2 (and
##  Cox likewise), since the standard arm was the one fit that phase 1 and
##  phase 2 couldn't already share.
##
##  Set `verify_noop = TRUE` to restore the full independent check -- do
##  this after any change to the entry.time C code in the forked package,
##  since that is the one thing this guarantee actually depends on.

run_replication <- function(rep_id, setup, sim,
                            scorer = scorer_mad_vs_truth,
                            m_test = 2000L,
                            verify_noop = FALSE,
                            t_star = NULL,
                            window_q = c(0.1, 0.9)) {
  seed_r <- setup$meta$master_seed + 1000L + rep_id
  set.seed(seed_r)

  tg   <- setup$time_grid
  tau  <- if (is.null(setup$tau)) Inf else setup$tau
  ## Forest settings: one set per fit when the review-2 pilot chose them
  ## (rsf_hp_blind / rsf_hp_aware / rsf_hp_ref); otherwise the shared rsf_hp.
  hp_blind <- if (is.null(setup$rsf_hp_blind)) setup$rsf_hp else setup$rsf_hp_blind
  hp_aware <- if (is.null(setup$rsf_hp_aware)) setup$rsf_hp else setup$rsf_hp_aware
  hp_ref   <- if (is.null(setup$rsf_hp_ref))   hp_blind      else setup$rsf_hp_ref
  arms       <- build_arms(hp_blind)
  arms_aware <- build_arms(hp_aware)
  arms_ref   <- build_arms(hp_ref)

  ## ---- one training sample, shared by both phases ----
  train <- sim$draw_train(setup)
  xn    <- setdiff(names(train), c("entry", "time", "status"))
  stopifnot(length(xn) > 0, all(c("entry", "time", "status") %in% names(train)))
  d     <- train[, c(xn, "time", "status")]      # entry withheld
  entry <- train$entry
  time  <- train$time
  status <- train$status
  zero  <- rep(0, nrow(d))

  ## ---- version-B test sample: population covariates, true event times ----
  Xtest <- sim$draw_test(setup, m_test)
  if (is.null(colnames(Xtest))) colnames(Xtest) <- xn
  stopifnot(identical(colnames(Xtest), xn))
  Ttest <- sim$draw_test_time(Xtest, setup)
  Xtest_df <- as.data.frame(Xtest)
  ctx <- list(Strue = sim$truth(Xtest, tg, setup))

  run_arm <- function(key, e, arm_set = arms, data = d) {
    a   <- arm_set[[key]]
    t0  <- proc.time()[["elapsed"]]
    fit <- a$fit(data, e, xn, -seed_r)
    secs <- proc.time()[["elapsed"]] - t0
    c(list(fit = fit, seconds = secs), a$pred(fit, Xtest, Xtest_df, tg))
  }

  r_cox_p1  <- run_arm("cox_lt",  zero)
  r_rsf_p1  <- run_arm("rsf_lt",  zero)
  r_cox_p2  <- run_arm("cox_lt",  entry)
  r_rsf_p2  <- run_arm("rsf_lt",  entry, arms_aware)

  ## ---- reference: same study without truncation (entry 0, same censoring
  ## rule), drawn after the training and test samples so they are unchanged ----
  s0 <- setup; s0$ltrc$cU <- 0; s0$ltrc$cL <- 0
  ref <- sim$draw_train(s0)
  stopifnot(identical(setdiff(names(ref), c("entry", "time", "status")), xn), all(ref$entry == 0))
  d_ref <- ref[, c(xn, "time", "status")]
  r_cox_ref <- run_arm("cox_std", rep(0, nrow(d_ref)), arms_ref, d_ref)
  r_rsf_ref <- run_arm("rsf_lt",  rep(0, nrow(d_ref)), arms_ref, d_ref)

  if (verify_noop) {
    r_cox_std <- run_arm("cox_std", zero)
    r_rsf_std <- run_arm("rsf_std", zero)
    noop <- c(cox = max(abs(r_cox_std$S - r_cox_p1$S)),
              rsf = max(abs(r_rsf_std$S - r_rsf_p1$S)))
  } else {
    r_cox_std <- r_cox_p1        # proven identical; see block comment above
    r_rsf_std <- r_rsf_p1
    noop <- c(cox = NA_real_, rsf = NA_real_)
  }

  R <- list(p1_cox_std = r_cox_std, p1_cox_lt = r_cox_p1,
            p1_rsf_std = r_rsf_std, p1_rsf_lt = r_rsf_p1,
            p2_cox_std = r_cox_std, p2_cox_lt = r_cox_p2,
            p2_rsf_std = r_rsf_std, p2_rsf_lt = r_rsf_p2)[ARM_KEYS]

  ## ---- MAD against the true curves (test covariates) ----
  sc <- lapply(R, function(r) score_arm(r$S, ctx, scorer))

  ## ---- own-data curves and risk scores (RSF OOB, Cox in-sample) ----
  Xtrain <- as.matrix(d[, xn, drop = FALSE])
  own <- lapply(R, function(r) {
    if (inherits(r$fit, "coxph")) {
      list(S = cox_survival_matrix(r$fit, Xtrain, tg),
           M = cox_mortality(r$fit, Xtrain, tg))
    } else {
      list(S = step_to_grid(r$fit$survival.oob, r$fit$time.interest, tg),
           M = r$fit$predicted.oob)
    }
  })
  M_own  <- sapply(own, `[[`, "M")
  M_test <- sapply(R, `[[`, "M")
  stopifnot(!anyNA(M_own), !anyNA(M_test))

  k_star <- if (is.null(t_star)) which.min(abs(tg - median(Ttest))) else which.min(abs(tg - t_star))
  ts     <- tg[k_star]
  lo     <- unname(quantile(time[status == 1], window_q[1]))
  hi     <- unname(quantile(time[status == 1], window_q[2]))
  in_win <- tg >= lo & tg <= hi

  ## ---- version A ----
  cindex_A <- vapply(ARM_KEYS, function(k)
    get.cindex(time, status, M_own[, k], entry = entry), numeric(1))
  cindex_A_surv <- vapply(ARM_KEYS, function(k)
    get.cindex(time, status, surv_risk_score(own[[k]]$S), entry = entry), numeric(1))
  bA <- lapply(ARM_KEYS, function(k) brier_A(own[[k]]$S, M_own[, k], tg, time, status, entry))
  aA <- lapply(ARM_KEYS, function(k) auc_A(own[[k]]$S, M_own[, k], tg, time, status, entry))
  cA <- lapply(ARM_KEYS, function(k) calibration_A(own[[k]]$S[, k_star], ts, time, status, entry))

  ## ---- version B ----
  cindex_B_all <- cindex_B(Ttest, M_test)
  cindex_B_win <- cindex_B(Ttest, M_test, lo, hi)
  bB <- lapply(ARM_KEYS, function(k) brier_B(R[[k]]$S, Ttest, tg))
  aB_curve <- lapply(ARM_KEYS, function(k) auc_B_curve(R[[k]]$S, Ttest, tg))
  cB <- lapply(ARM_KEYS, function(k) calibration_B(R[[k]]$S[, k_star], ts, Ttest))

  ## ---- review 2: signed bias, reference fits, KM baselines, true model ----
  ## Extra rows are scored on the same test sample with the version-B metrics.
  bias_t <- lapply(R, function(r) colMeans(r$S - ctx$Strue))
  km_curve <- function(e) {
    km <- km_lt(e, time, status)
    matrix(km_at(km, tg), nrow(Xtest), length(tg), byrow = TRUE)
  }
  S_extra <- list(ref_cox = r_cox_ref$S, ref_rsf = r_rsf_ref$S,
                  km_blind = km_curve(zero), km_aware = km_curve(entry), truth = ctx$Strue)
  M_extra <- sapply(names(S_extra), function(k) {
    if (k == "ref_cox") return(r_cox_ref$M)
    if (k == "ref_rsf") return(r_rsf_ref$M)
    rowSums(-log(pmax(S_extra[[k]], 1e-300)))      # summed cumulative hazard
  })
  extra_metrics <- t(sapply(names(S_extra), function(k) {
    S <- S_extra[[k]]
    c(overall  = mean(abs(S - ctx$Strue)),
      bias     = mean(S - ctx$Strue),
      cindex_B = unname(cindex_B(Ttest, M_extra[, k, drop = FALSE])),
      brier_B  = brier_B(S, Ttest, tg)$overall,
      auc_B    = 1 - trapz_mean(tg, auc_B_curve(S, Ttest, tg)),
      calib_B  = calibration_B(S[, k_star], ts, Ttest)$ce)
  }))
  fit_seconds <- c(cox_blind = r_cox_p1$seconds, cox_aware = r_cox_p2$seconds,
                   rsf_blind = r_rsf_p1$seconds, rsf_aware = r_rsf_p2$seconds,
                   cox_ref = r_cox_ref$seconds, rsf_ref = r_rsf_ref$seconds)

  ## ---- version C ----
  pi_fun <- pi_hat_fun(entry, time, status, tau)
  pi_ev  <- pi_fun(time[status == 1])
  cindex_C_win <- cindex_C(time, status, entry, M_own, pi_ev, lo, hi)
  aC_curve <- lapply(ARM_KEYS, function(k) auc_C_curve(own[[k]]$S, time, status, entry, pi_ev, tg))

  named <- function(x) setNames(x, ARM_KEYS)
  vec   <- function(lst, f) named(vapply(lst, f, numeric(1)))
  mat   <- function(lst) { m <- do.call(rbind, lst); rownames(m) <- ARM_KEYS; m }

  list(
    overall     = vapply(sc, `[[`, numeric(1), "overall"),
    by_time     = do.call(rbind, lapply(sc, `[[`, "by_time")),
    noop        = noop,
    ## version A (entered cohort, training sample)
    cindex      = cindex_A,
    cindex_A_surv = cindex_A_surv,
    brier       = vec(bA, function(x) x$overall),
    brier_by_time = mat(lapply(bA, `[[`, "by_time")),
    auc         = vec(aA, function(x) x$overall),
    auc_by_time = mat(lapply(aA, `[[`, "by_time")),
    calib_A     = vec(cA, function(x) x$ce),
    calib_A_groups = lapply(setNames(cA, ARM_KEYS), function(x) x[c("predicted", "observed")]),
    ## version B (time zero, test sample)
    cindex_B    = cindex_B_all,
    cindex_B_win = cindex_B_win,
    brier_B     = vec(bB, function(x) x$overall),
    brier_B_by_time = mat(lapply(bB, `[[`, "by_time")),
    auc_B       = vec(aB_curve, function(x) 1 - trapz_mean(tg, x)),
    auc_B_win   = vec(aB_curve, function(x) 1 - trapz_mean(tg[in_win], x[in_win])),
    auc_B_by_time = 1 - mat(aB_curve),
    calib_B     = vec(cB, function(x) x$ce),
    calib_B_groups = lapply(setNames(cB, ARM_KEYS), function(x) x[c("predicted", "observed")]),
    ## version C (IPW, training sample)
    cindex_C_win = cindex_C_win,
    auc_C_win   = vec(aC_curve, function(x) 1 - trapz_mean(tg[in_win], x[in_win])),
    auc_C_by_time = 1 - mat(aC_curve),
    ## review 2 additions
    bias        = vapply(bias_t, mean, numeric(1)),
    bias_by_time = do.call(rbind, bias_t),
    extra       = extra_metrics,
    fit_seconds = fit_seconds,
    hp_used     = rbind(blind = unlist(hp_blind), aware = unlist(hp_aware), ref = unlist(hp_ref)),
    ## evaluation settings for this replication
    settings    = c(t_star = ts, window_lo = lo, window_hi = hi,
                    censored = mean(status == 0), m_test = m_test)
  )
}


## ---------------------------------------------------------------------
##  5. The replication loop
## ---------------------------------------------------------------------
##  Replications are independent and each seeds itself from rep_id, so
##  distributing them across cores gives the same answer as a serial run.
##  Workers source the engine and the simulation's DGP rather than
##  receiving exported closures, so a worker sees exactly what the parent
##  document sees. Each runs rfsrc single-threaded to avoid
##  oversubscription.
##
##  The cluster is respawned every batch rather than created once and
##  reused for the whole run. Timing logs from real knits showed the
##  final (often small) batch running 15-40x slower per replication than
##  every batch before it -- consistent with memory that a long-lived
##  worker accumulates across repeated forest fits not being handed back
##  to the OS, eventually forcing a swap. A fresh worker process starts
##  with a clean slate. Measured cost of one full respawn cycle
##  (stopCluster + makeCluster + re-source + reload packages, 9 workers):
##  about 1.1 sec -- negligible next to multi-minute batches.

spawn_cluster <- function(srcs, n_cores,
                           package_provenance = simulation_package_provenance()) {
  ## Namespace-qualified so the engine keeps working if `parallel` happens
  ## not to be attached — e.g. when knitr serves the sourcing chunk from
  ## cache, which restores that chunk's objects but not its library() calls.
  ## Workers must use the implementation represented by the cache key,
  ## including when the parent loaded it from an isolated library.
  library_paths <- unique(c(vapply(package_provenance$packages,
                                   function(p) dirname(p$path), character(1)), .libPaths()))
  cl <- parallel::makeCluster(n_cores)
  tryCatch({
    parallel::clusterExport(cl, c("srcs", "library_paths", "package_provenance"),
                             envir = environment())
    parallel::clusterEvalQ(cl, {
      .libPaths(library_paths)
      for (s in srcs) source(s)
      actual <- simulation_package_provenance(names(package_provenance$packages))
      if (!identical(actual, package_provenance)) {
        stop("Worker package implementation differs from simulation provenance. Restart R and rerun.")
      }
      options(rf.cores = 1, mc.cores = 1)
      NULL
    })
    cl
  }, error = function(e) {
    parallel::stopCluster(cl)
    stop(e)
  })
}

## Fixed calibration time t* for a scenario: the population median event
## time, from a large draw, snapped to the time grid. Drawn under its own
## seed; replications reseed themselves, so this does not affect them.
scenario_t_star <- function(setup, sim, n = 20000L) {
  set.seed(setup$meta$master_seed + 7L)
  X <- sim$draw_test(setup, n)
  tg <- setup$time_grid
  tg[which.min(abs(tg - median(sim$draw_test_time(X, setup))))]
}

run_experiment <- function(n_rep, setup, sim, sources,
                           scorer = scorer_mad_vs_truth,
                           m_test = 2000L,
                           n_cores = max(1L, parallel::detectCores() - 1L),
                           verify_noop = FALSE,
                           package_provenance = simulation_package_provenance()) {
  srcs <- normalizePath(sources, mustWork = TRUE)
  if (!identical(package_provenance, simulation_package_provenance())) {
    stop("Installed packages changed since the simulation cache key was computed. Restart R and rerun.")
  }
  t_star <- scenario_t_star(setup, sim)

  batches <- split(seq_len(n_rep), ceiling(seq_len(n_rep) / n_cores))
  res <- vector("list", n_rep)
  t0  <- Sys.time()
  done <- 0L

  n_fits <- if (verify_noop) 6L else 4L
  cat(sprintf("running %d reps x %d fits on %d cores (respawned/batch), t* = %.4g...\n",
              n_rep, n_fits, n_cores, t_star))
  for (b in batches) {
    cl <- spawn_cluster(srcs, n_cores, package_provenance)
    res[b] <- tryCatch(
      parallel::parLapply(cl, b, run_replication, setup = setup,
                          sim = sim, scorer = scorer, m_test = m_test,
                          verify_noop = verify_noop, t_star = t_star),
      finally = parallel::stopCluster(cl)
    )
    done <- done + length(b)
    el <- as.numeric(difftime(Sys.time(), t0, units = "mins"))
    cat(sprintf("  %3d/%d  (%.1f min elapsed, ~%.1f min left)\n",
                done, n_rep, el, el / done * (n_rep - done)))
  }
  combine_replications(res, setup, sim, scorer, m_test, t_star, package_provenance)
}

## Per-replication results -> one result object. Scalar fields become
## n_rep x 8 data frames; curves are averaged over replications with
## na.rm (a grid time can be undefined in some replications).
combine_replications <- function(res, setup, sim, scorer, m_test, t_star,
                                 package_provenance) {
  n_rep <- length(res)
  frame <- function(f) as.data.frame(do.call(rbind, lapply(res, `[[`, f)))
  curve <- function(f) {
    st <- simplify2array(lapply(res, `[[`, f))
    m  <- apply(st, c(1, 2), mean, na.rm = TRUE)
    m[is.nan(m)] <- NA_real_
    rownames(m) <- ARM_KEYS
    m
  }
  groups <- function(f) lapply(setNames(ARM_KEYS, ARM_KEYS), function(k) {
    list(predicted = rowMeans(sapply(res, function(r) r[[f]][[k]]$predicted)),
         observed  = rowMeans(sapply(res, function(r) r[[f]][[k]]$observed), na.rm = TRUE))
  })
  scalar_fields <- c("overall", "noop", "cindex", "cindex_A_surv", "brier", "auc",
                     "calib_A", "cindex_B", "cindex_B_win", "brier_B", "auc_B",
                     "auc_B_win", "calib_B", "cindex_C_win", "auc_C_win", "settings",
                     "bias", "fit_seconds")
  curve_fields <- c("by_time", "brier_by_time", "auc_by_time", "brier_B_by_time",
                    "auc_B_by_time", "auc_C_by_time", "bias_by_time")
  out <- c(setNames(lapply(scalar_fields, frame), scalar_fields),
           setNames(lapply(curve_fields, curve), curve_fields))
  c(out, list(
    calib_A_groups = groups("calib_A_groups"),
    calib_B_groups = groups("calib_B_groups"),
    ## extra rows (reference fits, KM baselines, true model): reps x metrics per row
    extra        = lapply(setNames(rownames(res[[1]]$extra), rownames(res[[1]]$extra)), function(k)
                     as.data.frame(do.call(rbind, lapply(res, function(r) r$extra[k, ])))),
    hp_used      = res[[1]]$hp_used,
    tgrid        = setup$time_grid,
    t_star       = t_star,
    n_rep        = n_rep,
    m_test       = m_test,
    scorer_label = scorer$label,
    cindex_label = "Concordance error 1-C, version A (entered cohort, training sample), mortality score",
    brier_label  = "Integrated Brier score, version A (entered cohort, training sample)",
    auc_label    = "Time-averaged AUC error 1-AUC, version A (entered cohort, training sample)",
    sim_name     = sim$name,
    package_provenance = package_provenance
  ))
}


## Tables and plots live in sim_report.R, which is intentionally excluded
## from the loop chunk's cache.extra hash so presentation can change
## without invalidating a completed run.
