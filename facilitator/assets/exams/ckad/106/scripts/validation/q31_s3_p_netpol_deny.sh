#!/bin/bash
# Question 31 step 3: policyTypes contains 'Ingress'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_netpol_deny 3
