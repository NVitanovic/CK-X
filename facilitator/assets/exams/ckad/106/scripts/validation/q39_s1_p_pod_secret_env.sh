#!/bin/bash
# Question 39 step 1: pod/secret-pod exists in namespace p-pod-secret-env
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_secret_env 1
