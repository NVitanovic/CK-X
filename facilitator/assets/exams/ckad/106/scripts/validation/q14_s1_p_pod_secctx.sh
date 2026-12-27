#!/bin/bash
# Question 14 step 1: pod/secure exists in namespace p-pod-secctx
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_secctx 1
