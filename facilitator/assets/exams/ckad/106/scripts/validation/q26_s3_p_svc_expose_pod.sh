#!/bin/bash
# Question 26 step 3: port = '80'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_expose_pod 3
