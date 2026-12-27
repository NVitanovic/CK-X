#!/bin/bash
# Question 4 step 3: pod/nginx-configmap exists in namespace default
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q04 3
