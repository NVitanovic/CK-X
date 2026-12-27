#!/bin/bash
# Question 41 step 3: parallelism = '2'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_job_completions 3
