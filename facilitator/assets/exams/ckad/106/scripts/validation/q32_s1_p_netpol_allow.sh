#!/bin/bash
# Question 32 step 1: networkpolicy/db-allow-frontend exists in namespace p-netpol-allow
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_netpol_allow 1
