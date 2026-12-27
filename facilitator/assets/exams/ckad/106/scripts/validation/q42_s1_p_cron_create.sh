#!/bin/bash
# Question 42 step 1: cronjob/tick exists in namespace p-cron-create
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_cron_create 1
