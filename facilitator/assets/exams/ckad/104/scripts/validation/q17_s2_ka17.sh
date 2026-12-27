#!/bin/bash
# Question 17 step 2: deploy/test-init-container exists in namespace mars
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka17 2
