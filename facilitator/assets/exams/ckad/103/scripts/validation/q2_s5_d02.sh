#!/bin/bash
# Question 2 step 5: busybox2.log does not contain 'hello from busybox1'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d02 5
