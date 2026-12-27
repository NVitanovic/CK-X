#!/bin/bash
# Question 11 step 2: runAsUser = 30000 (pod or container level)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q29 2
