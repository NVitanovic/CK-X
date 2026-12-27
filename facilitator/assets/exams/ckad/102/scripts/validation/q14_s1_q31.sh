#!/bin/bash
# Question 14 step 1: deploy/current-krill-deployment exists in namespace goshawk
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q31 1
