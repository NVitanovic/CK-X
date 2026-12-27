#!/bin/bash
# Question 16 step 1: pod/counter exists in namespace default
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q07 1
