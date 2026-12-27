#!/bin/bash
# Question 4 step 3: env LOG_LEVEL = 'debug'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_env 3
