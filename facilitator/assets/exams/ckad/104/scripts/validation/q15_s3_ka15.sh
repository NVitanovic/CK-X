#!/bin/bash
# Question 15 step 3: deploy/web-moon has all replicas ready
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka15 3
