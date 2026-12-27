#!/bin/bash
# Question 43 step 1: job/manual-1 exists in namespace p-job-from-cron
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_job_from_cron 1
