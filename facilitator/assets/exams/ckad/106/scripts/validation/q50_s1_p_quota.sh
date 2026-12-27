#!/bin/bash
# Question 50 step 1: resourcequota/compute-q exists in namespace p-quota
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_quota 1
