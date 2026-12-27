#!/bin/bash
# Question 22 step 3: maxReplicas = '6'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_hpa 3
