#!/bin/bash
# Question 38 step 2: type = 'kubernetes.io/dockerconfigjson'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_secret_docker 2
