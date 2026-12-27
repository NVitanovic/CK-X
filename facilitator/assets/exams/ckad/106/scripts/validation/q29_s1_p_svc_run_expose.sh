#!/bin/bash
# Question 29 step 1: pod/cache exists in namespace p-svc-run-expose
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_run_expose 1
