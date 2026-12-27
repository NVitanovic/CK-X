#!/bin/bash
# Question 29 step 2: pod image = 'redis:7'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_run_expose 2
