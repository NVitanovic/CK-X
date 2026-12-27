#!/bin/bash
# Question 2 step 2: readinessProbe path = '/healthz'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q20 2
