#!/bin/bash
# Question 5 step 3: command/args contains 'echo done'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_never 3
