#!/bin/bash
# Question 40 step 3: command contains 'echo hello ckad'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_job_create 3
