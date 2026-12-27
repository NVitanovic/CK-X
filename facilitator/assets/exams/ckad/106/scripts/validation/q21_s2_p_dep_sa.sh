#!/bin/bash
# Question 21 step 2: runner serviceAccountName = 'deployer'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_sa 2
