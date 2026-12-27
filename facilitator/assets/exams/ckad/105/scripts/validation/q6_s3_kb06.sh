#!/bin/bash
# Question 6 step 3: command contains 'touch /tmp/ready'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb06 3
