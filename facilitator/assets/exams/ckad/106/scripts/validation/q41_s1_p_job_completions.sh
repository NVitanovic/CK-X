#!/bin/bash
# Question 41 step 1: job/batch exists in namespace p-job-completions
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_job_completions 1
