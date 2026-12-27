#!/bin/bash
# Question 9 step 1: pod/victim is gone
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_delete 1
