#!/bin/bash
# Question 22 step 2: minReplicas = '2'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_hpa 2
