#!/bin/bash
# Question 32 step 4: port = '5432'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_netpol_allow 4
