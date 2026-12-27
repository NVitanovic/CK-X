#!/bin/bash
# Question 1 step 6: pvc/task-pv-claim exists in namespace default
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q18 6
