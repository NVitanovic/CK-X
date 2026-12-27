#!/bin/bash
# Question 8 step 4: readinessProbe exec contains 'cat /tmp/ready'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb06 4
