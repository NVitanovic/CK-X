#!/bin/bash
# Question 12 step 3: volumeMounts[].mountPath contains '/usr/share/nginx/html'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_cm_vol 3
