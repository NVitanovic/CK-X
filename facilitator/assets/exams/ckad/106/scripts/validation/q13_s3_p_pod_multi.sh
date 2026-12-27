#!/bin/bash
# Question 13 step 3: main image = 'nginx:1.25'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_multi 3
