#!/bin/bash
# Question 16 step 2: /opt/KDOB00201/log_Output.txt contains 'ckad-log'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q07 2
