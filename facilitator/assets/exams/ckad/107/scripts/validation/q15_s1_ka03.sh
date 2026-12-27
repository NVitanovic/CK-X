#!/bin/bash
# Question 15 step 1: /opt/course/a3/job.yaml contains 'kind: Job'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka03 1
