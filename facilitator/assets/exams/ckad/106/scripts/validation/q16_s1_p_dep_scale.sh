#!/bin/bash
# Question 16 step 1: frontend replicas = '5'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_scale 1
