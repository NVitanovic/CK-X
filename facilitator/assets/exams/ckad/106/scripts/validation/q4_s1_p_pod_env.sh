#!/bin/bash
# Question 4 step 1: pod/envpod exists in namespace p-pod-env
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_env 1
