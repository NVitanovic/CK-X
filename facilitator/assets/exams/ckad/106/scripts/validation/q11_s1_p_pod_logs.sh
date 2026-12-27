#!/bin/bash
# Question 11 step 1: talker.log exists
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_logs 1
