#!/bin/bash
# Question 2 step 2: cronjob/hello exists in namespace default
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q14 2
