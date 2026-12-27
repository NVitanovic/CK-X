#!/bin/bash
# Question 32 step 2: podSelector app = 'db'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_netpol_allow 2
