#!/bin/bash
# Question 31 step 1: networkpolicy/default-deny-ingress exists in namespace p-netpol-deny
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_netpol_deny 1
