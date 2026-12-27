#!/bin/bash
# Question 12 step 1: pod/cm-pod exists in namespace p-pod-cm-vol
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_cm_vol 1
