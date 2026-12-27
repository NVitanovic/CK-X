#!/bin/bash
# Question 15 step 2: job/neb-new-job exists in namespace neptune
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka03 2
