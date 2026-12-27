#!/bin/bash
# Question 39 step 2: DB_PASS secretKeyRef.name = 'db-secret'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_secret_env 2
