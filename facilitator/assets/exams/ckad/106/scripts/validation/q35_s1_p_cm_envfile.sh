#!/bin/bash
# Question 35 step 1: configmap/env-cfg exists in namespace p-cm-envfile
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_cm_envfile 1
