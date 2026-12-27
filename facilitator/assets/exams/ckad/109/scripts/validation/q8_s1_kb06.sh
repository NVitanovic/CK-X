#!/bin/bash
# Question 8 step 1: pod/pod6 exists in namespace default
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb06 1
