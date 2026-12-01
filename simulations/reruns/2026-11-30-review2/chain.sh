#!/bin/zsh
# Pilot -> apply settings -> full run -> zero-entry check. Logs in chain.log.
set -e
RUN=/Users/shakedcaspi/Documents/tau/randomForestSRC/simulations/reruns/2026-11-30-review2; ZC=/Users/shakedcaspi/Documents/tau/randomForestSRC/simulations/reruns/2026-11-30-zero-entry-check
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> $RUN/chain.log; }
log "waiting for pilot"
until grep -q "PILOT COMPLETED" $RUN/pilot.log; do
  pgrep -f pilot_tune.R >/dev/null || { log "PILOT STOPPED WITHOUT COMPLETING"; exit 1; }
  sleep 60
done
log "pilot completed; applying settings"
Rscript $RUN/apply_settings.R $RUN >> $RUN/chain.log 2>&1
log "full run started"
Rscript $RUN/run_all.R $RUN 100 4 > $RUN/run.log 2>&1 || { log "FULL RUN FAILED"; exit 1; }
grep -q "ALL SCENARIOS COMPLETED" $RUN/run.log || { log "FULL RUN DID NOT COMPLETE"; exit 1; }
log "full run completed; zero-entry check started"
cd /Users/shakedcaspi/Documents/tau/randomForestSRC
Rscript $ZC/run_check.R $RUN $ZC > $ZC/run.log 2>&1 || { log "ZERO-ENTRY CHECK FAILED"; exit 1; }
log "ALL DONE"
