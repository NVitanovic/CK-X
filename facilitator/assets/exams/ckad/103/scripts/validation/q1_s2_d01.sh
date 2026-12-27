#!/bin/bash
# Question 1 step 2: /opt/drills/d01/all-pods.txt contains 'kube-system' (+1 more)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d01 2
