#!/bin/bash
# Question 42 step 2: schedule = '*/5 * * * *'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_cron_create 2
