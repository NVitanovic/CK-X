#!/bin/bash
# Question 3 step 3: command/args contains 'sleep 3600'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_cmd 3
