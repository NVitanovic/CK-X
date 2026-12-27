#!/bin/bash
# Question 8 step 1: netpol/default-deny exists in namespace drill-netpol
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d08 1
