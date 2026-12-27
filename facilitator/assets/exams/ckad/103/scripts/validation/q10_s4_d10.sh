#!/bin/bash
# Question 10 step 4: cronjob/date-job exists in namespace drill-jobs (+2 more)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d10 4
