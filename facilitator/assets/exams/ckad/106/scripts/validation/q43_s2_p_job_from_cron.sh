#!/bin/bash
# Question 43 step 2: created from cronjob = 'manual'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_job_from_cron 2
