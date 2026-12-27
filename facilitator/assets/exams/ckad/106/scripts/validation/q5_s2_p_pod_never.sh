#!/bin/bash
# Question 5 step 2: restartPolicy = 'Never'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_never 2
