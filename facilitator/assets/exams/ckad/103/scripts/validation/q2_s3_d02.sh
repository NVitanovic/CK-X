#!/bin/bash
# Question 2 step 3: busybox3 command contains 'hello from busybox3'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d02 3
