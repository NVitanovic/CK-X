#!/bin/bash
# Question 6 step 7: deploy/cassini has all replicas ready
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka06 7
