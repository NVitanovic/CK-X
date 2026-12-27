#!/bin/bash
# Question 2 step 4: /opt/drills/d02/busybox2.log contains 'hello from busybox2'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d02 4
