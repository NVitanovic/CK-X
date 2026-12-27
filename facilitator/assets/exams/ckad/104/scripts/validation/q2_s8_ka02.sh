#!/bin/bash
# Question 2 step 8: deploy/neptune-10ab has all replicas ready
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka02 8
