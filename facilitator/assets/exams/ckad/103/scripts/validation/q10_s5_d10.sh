#!/bin/bash
# Question 10 step 5: /opt/drills/d10/date-job.yaml contains 'kind: CronJob'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d10 5
