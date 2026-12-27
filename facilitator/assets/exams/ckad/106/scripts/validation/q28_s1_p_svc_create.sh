#!/bin/bash
# Question 28 step 1: service/redis exists in namespace p-svc-create
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_create 1
