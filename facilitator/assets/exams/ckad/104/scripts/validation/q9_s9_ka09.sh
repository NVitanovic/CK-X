#!/bin/bash
# Question 9 step 9: deploy/holy-api has all replicas ready
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka09 9
