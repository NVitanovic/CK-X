#!/bin/bash
# Question 16 step 6: deploy/walnut-app has all replicas ready
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb11 6
