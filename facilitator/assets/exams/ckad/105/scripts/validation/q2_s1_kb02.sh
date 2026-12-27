#!/bin/bash
# Question 2 step 1: pod/pod1 exists in namespace default
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb02 1
