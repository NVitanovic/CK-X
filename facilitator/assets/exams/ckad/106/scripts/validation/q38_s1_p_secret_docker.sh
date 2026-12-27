#!/bin/bash
# Question 38 step 1: secret/regcred exists in namespace p-secret-docker
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_secret_docker 1
