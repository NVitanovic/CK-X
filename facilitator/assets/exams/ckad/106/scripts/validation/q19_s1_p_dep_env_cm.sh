#!/bin/bash
# Question 19 step 1: configMap reference in pod template contains 'app-config'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_env_cm 1
