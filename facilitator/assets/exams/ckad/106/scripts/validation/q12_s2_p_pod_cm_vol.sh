#!/bin/bash
# Question 12 step 2: volumes[].configMap.name contains 'web-content'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_cm_vol 2
