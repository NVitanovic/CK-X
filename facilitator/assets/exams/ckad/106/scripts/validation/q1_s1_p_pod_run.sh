#!/bin/bash
# Question 1 step 1: pod/nginx exists in namespace p-pod-run
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_run 1
