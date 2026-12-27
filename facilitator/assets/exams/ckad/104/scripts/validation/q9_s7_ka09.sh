#!/bin/bash
# Question 9 step 7: securityContext.privileged = 'false'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka09 7
