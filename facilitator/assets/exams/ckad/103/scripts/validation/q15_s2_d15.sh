#!/bin/bash
# Question 15 step 2: pod/nginx exists in namespace drill-node
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d15 2
