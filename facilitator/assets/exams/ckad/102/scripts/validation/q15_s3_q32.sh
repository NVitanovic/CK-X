#!/bin/bash
# Question 15 step 3: limits.memory = 512Mi (half of the 1Gi max)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q32 3
