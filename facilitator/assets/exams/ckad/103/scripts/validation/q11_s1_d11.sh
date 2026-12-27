#!/bin/bash
# Question 11 step 1: deploy/webapp exists in namespace drill-deploy
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d11 1
