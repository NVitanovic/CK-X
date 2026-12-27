#!/bin/bash
# Question 13 step 5: helper command contains 'sleep 3600'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_multi 5
