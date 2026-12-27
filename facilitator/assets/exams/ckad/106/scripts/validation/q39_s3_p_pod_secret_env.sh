#!/bin/bash
# Question 39 step 3: DB_PASS secretKeyRef.key = 'password'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_secret_env 3
