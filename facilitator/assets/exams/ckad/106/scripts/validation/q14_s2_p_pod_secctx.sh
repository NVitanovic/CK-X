#!/bin/bash
# Question 14 step 2: runAsUser = 1000 (pod or container level)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_secctx 2
