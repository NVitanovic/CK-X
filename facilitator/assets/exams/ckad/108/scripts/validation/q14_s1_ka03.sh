#!/bin/bash
# Question 14 step 1: /opt/course/3/job.yaml contains 'kind: Job'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka03 1
