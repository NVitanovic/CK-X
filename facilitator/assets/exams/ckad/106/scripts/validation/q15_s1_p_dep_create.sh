#!/bin/bash
# Question 15 step 1: deployment/api exists in namespace p-dep-create
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_create 1
