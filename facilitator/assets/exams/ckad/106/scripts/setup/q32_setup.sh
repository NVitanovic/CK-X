#!/bin/bash
# Question 32 — (YAML) Allow traffic between labelled pods  (ckad-trainer task p_netpol_allow)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" setup p_netpol_allow
