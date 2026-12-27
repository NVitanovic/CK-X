#!/bin/bash
# Question 10 step 8: container allowPrivilegeEscalation = 'false'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb05 8
