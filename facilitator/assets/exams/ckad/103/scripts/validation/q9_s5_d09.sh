#!/bin/bash
# Question 9 step 5: pvc/task-pv-claim exists in namespace drill-pv
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d09 5
