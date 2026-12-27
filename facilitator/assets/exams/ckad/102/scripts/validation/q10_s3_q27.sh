#!/bin/bash
# Question 10 step 3: pod/nginx-secret exists in namespace default
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q27 3
