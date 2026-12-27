#!/bin/bash
# Question 15 step 1: deploy/hello-deploy exists in namespace app-broken
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q15 1
