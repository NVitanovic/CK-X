#!/bin/bash
# Question 38 step 4: .dockerconfigjson contains '"username":"ckad"'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_secret_docker 4
