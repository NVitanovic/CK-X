#!/bin/bash
# Question 45 step 1: role/pod-reader exists in namespace p-role-create
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_role_create 1
