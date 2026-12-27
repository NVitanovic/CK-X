#!/bin/bash
# Question 13 step 4: helper image = 'busybox:1.36'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_multi 4
