#!/bin/bash
# Question 6 step 1: pod/limited exists in namespace p-pod-res
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_res 1
