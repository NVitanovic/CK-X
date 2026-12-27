#!/bin/bash
# Question 14 step 3: allowPrivilegeEscalation = 'false'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_secctx 3
