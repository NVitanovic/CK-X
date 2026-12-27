#!/bin/bash
# Question 3 step 1: pod/busy exists in namespace p-pod-cmd
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_cmd 1
