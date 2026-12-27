#!/bin/bash
# Question 46 step 1: rolebinding/read-pods exists in namespace p-rolebinding
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_rolebinding 1
