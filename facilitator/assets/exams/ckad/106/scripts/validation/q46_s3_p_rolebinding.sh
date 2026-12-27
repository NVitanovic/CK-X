#!/bin/bash
# Question 46 step 3: can-i list pods as build-bot = 'yes'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_rolebinding 3
