#!/bin/bash
# Question 17 step 5: deploy/test-init-container has all replicas ready
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka17 5
