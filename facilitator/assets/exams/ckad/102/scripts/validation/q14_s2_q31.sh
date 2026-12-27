#!/bin/bash
# Question 14 step 2: deploy/canary-krill-deployment exists in namespace goshawk
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q31 2
