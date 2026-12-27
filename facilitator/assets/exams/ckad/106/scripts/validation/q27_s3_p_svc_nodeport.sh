#!/bin/bash
# Question 27 step 3: port = '80'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_nodeport 3
