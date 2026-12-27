#!/bin/bash
# Question 30 step 1: ingress/web-ing exists in namespace p-ing-create
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_ing_create 1
