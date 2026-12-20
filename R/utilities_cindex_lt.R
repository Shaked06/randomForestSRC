## Population concordance for left-truncated, right-censored data
## (Hartman, Kim, He & Kalbfleisch, 2023, Biometrics 79:1624-1634, Eq. 7).
## Pairs are as in the entry-restricted concordance C^LT (their Eq. 4):
## subject i has an event at T_i, and subject j is still under observation
## after T_i and had entered by T_i. Each pair gets weight 1 / pi(T_i)^2,
## where pi(t) = P(entered by t and not yet censored at t) is the same
## estimate used by the left-truncated AUC (auc.lt.pi: Wang 1991 weights for
## the entry distribution and the Kaplan--Meier of residual censoring). The
## weights make the score describe the whole source population rather than
## the subjects who happened to be observed. Hartman et al. restrict events
## to a window in which pi is not too small; 'window' gives it in time units.
## Returns the concordance error 1 - C, as get.cindex does.
cindex.lt.population <- function(time, status, predicted, entry,
                                 admin.cutoff = Inf, window = NULL) {
  if (!is.numeric(admin.cutoff) || length(admin.cutoff) != 1L ||
      is.na(admin.cutoff) || admin.cutoff <= 0) {
    stop("admin.cutoff must be a single positive number (Inf if there is none)")
  }
  if (!is.null(window) && (!is.numeric(window) || length(window) != 2L ||
                           anyNA(window) || window[1] >= window[2])) {
    stop("window must be two increasing times c(lower, upper)")
  }
  if (anyNA(time) || anyNA(status) || any(!status %in% c(0, 1))) {
    stop("population concordance requires known follow-up times and binary event status (0 = censored, 1 = event)")
  }
  ## pi uses every subject with a known outcome; subjects with a missing
  ## prediction are left out of the pairs only (as in the left-truncated AUC).
  pi.fun <- auc.lt.pi(entry, time, status, admin.cutoff)
  ok <- !is.na(predicted)
  events <- which(status == 1 & ok)
  if (!is.null(window)) {
    events <- events[time[events] > window[1] & time[events] < window[2]]
  }
  pi.event <- pi.fun(time[events])
  events <- events[pi.event > 0]
  pi.event <- pi.event[pi.event > 0]
  num <- den <- 0
  for (k in seq_along(events)) {
    i <- events[k]
    m <- predicted[ok & time > time[i] & entry <= time[i]]
    if (!length(m)) next
    w <- pi.event[k]^-2
    num <- num + w * (sum(predicted[i] > m) + 0.5 * sum(predicted[i] == m))
    den <- den + w * length(m)
  }
  if (den == 0) return(NA_real_)
  1 - num / den
}
