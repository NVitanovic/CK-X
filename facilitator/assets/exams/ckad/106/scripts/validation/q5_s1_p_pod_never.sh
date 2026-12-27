#!/bin/bash
# Question 5 step 1: pod/oneshot exists in namespace p-pod-never
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_never 1
