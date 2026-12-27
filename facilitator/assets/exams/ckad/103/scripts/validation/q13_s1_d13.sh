#!/bin/bash
# Question 13 step 1: pod/busybox exists in namespace drill-adhoc (+2 more)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d13 1
