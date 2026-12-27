#!/bin/bash
# Question 12 step 5: deploy/slow-starter has all replicas ready
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka08 5
