#!/bin/zsh
R=/Users/shakedcaspi/Documents/tau/randomForestSRC/simulations/reruns/2026-11-25-review1
until grep -q "SCENARIO 03_rist_scenario1_lt completed" $R/run.log; do sleep 15; done
kill 30448; sleep 2
pkill -f "parallel:::.workRSOCK"
sleep 3
cd $R
nohup Rscript run_rest.R $R 100 3 > run-part2-reduced.log 2>&1 &
P=$!
caffeinate -dims -w $P &
echo "relaunched $P at $(date)"
wait $P
echo "finished at $(date)"; tail -5 run-part2-reduced.log
