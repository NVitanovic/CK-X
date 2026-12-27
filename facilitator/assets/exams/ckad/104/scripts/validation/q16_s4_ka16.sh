#!/bin/bash
# Question 16 step 4: sidecar restartPolicy (still a sidecar) = 'Always'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka16 4
