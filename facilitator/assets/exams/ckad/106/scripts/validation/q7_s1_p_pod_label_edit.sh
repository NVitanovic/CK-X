#!/bin/bash
# Question 7 step 1: pod/labeled exists in namespace p-pod-label-edit
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_label_edit 1
