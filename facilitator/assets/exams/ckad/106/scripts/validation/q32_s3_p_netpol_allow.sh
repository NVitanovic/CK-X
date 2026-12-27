#!/bin/bash
# Question 32 step 3: from podSelector app = 'frontend'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_netpol_allow 3
