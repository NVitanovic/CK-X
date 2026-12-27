#!/bin/bash
# Question 10 step 1: /opt/drills/d10/hello-job.yaml contains 'kind: Job'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d10 1
