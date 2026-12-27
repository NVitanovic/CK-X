#!/bin/bash
# Question 26 step 1: service/backend-svc exists in namespace p-svc-expose-pod
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_expose_pod 1
