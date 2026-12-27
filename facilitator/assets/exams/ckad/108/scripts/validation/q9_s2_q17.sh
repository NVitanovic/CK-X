#!/bin/bash
# Question 9 step 2: error.txt contains the liveness probe events
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q17 2
