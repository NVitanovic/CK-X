#!/bin/bash
# Question 28 step 2: type = 'ClusterIP'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_create 2
