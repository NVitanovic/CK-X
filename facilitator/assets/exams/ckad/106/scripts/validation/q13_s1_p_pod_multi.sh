#!/bin/bash
# Question 13 step 1: pod/sidecar-pod exists in namespace p-pod-multi
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_multi 1
