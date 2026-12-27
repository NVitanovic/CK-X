#!/bin/bash
# Question 40 step 1: job/hello exists in namespace p-job-create
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_job_create 1
