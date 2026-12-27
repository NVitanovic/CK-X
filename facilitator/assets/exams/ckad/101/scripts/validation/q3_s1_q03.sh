#!/bin/bash
# Question 3 step 1: pod/nginx-resources exists in namespace pod-resources
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q03 1
