#!/bin/bash
# Question 18 step 1: shop-api image = 'nginx:1.25'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_rollback 1
