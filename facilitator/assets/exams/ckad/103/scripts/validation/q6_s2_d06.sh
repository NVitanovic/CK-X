#!/bin/bash
# Question 6 step 2: pod/nginx exists in namespace drill-probe
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d06 2
