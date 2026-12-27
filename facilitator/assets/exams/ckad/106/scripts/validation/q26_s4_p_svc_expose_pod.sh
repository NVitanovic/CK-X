#!/bin/bash
# Question 26 step 4: targetPort = '8080'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_expose_pod 4
