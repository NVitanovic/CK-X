#!/bin/bash
# Question 2 step 1: pod/busybox exists in namespace drill-multi
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d02 1
