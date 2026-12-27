#!/bin/bash
# Question 31 step 2: podSelector (all pods) = '{}'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_netpol_deny 2
