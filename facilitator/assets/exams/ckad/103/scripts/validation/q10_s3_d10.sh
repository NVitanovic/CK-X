#!/bin/bash
# Question 10 step 3: /opt/drills/d10/job.log contains 'Hello I am from job'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d10 3
