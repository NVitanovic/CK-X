#!/bin/bash
# Question 38 step 3: .dockerconfigjson contains 'registry.example.com'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_secret_docker 3
