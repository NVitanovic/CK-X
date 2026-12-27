#!/bin/bash
# Question 10 step 2: job/hello-job exists in namespace drill-jobs (+3 more)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d10 2
