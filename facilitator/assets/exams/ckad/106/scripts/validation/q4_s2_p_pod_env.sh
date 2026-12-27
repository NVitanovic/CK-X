#!/bin/bash
# Question 4 step 2: env APP_ENV = 'prod'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_env 2
