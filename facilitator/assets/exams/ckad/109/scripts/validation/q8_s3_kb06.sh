#!/bin/bash
# Question 8 step 3: command contains 'touch /tmp/ready'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb06 3
