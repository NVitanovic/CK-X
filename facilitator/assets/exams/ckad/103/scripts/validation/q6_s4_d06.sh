#!/bin/bash
# Question 6 step 4: liveness path = '/healthz'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d06 4
