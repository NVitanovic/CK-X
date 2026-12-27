#!/bin/bash
# Question 49 step 1: namespace p-ns-create-dev label env = 'dev'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_ns_create 1
