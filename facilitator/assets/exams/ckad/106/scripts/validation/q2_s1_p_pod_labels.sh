#!/bin/bash
# Question 2 step 1: pod/web exists in namespace p-pod-labels
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_labels 1
