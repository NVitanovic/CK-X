#!/bin/bash
# Question 27 step 1: service/shop-np exists in namespace p-svc-nodeport
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_nodeport 1
