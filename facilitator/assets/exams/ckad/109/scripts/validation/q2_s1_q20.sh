#!/bin/bash
# Question 2 step 1: deploy/backend-deployment exists in namespace staging
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q20 1
