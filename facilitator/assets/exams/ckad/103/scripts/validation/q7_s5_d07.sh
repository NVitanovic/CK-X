#!/bin/bash
# Question 7 step 5: svc/nginx exists in namespace drill-svc
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d07 5
