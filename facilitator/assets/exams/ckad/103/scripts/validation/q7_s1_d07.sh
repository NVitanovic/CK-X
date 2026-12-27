#!/bin/bash
# Question 7 step 1: pod/nginx exists in namespace drill-svc
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d07 1
