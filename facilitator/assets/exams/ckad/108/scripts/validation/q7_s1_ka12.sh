#!/bin/bash
# Question 7 step 1: ingress/titan-ingress exists in namespace titan
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka12 1
