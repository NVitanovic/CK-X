#!/bin/bash
# Question 15 step 1: deploy/reporter exists in namespace cedar-limited
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb15 1
