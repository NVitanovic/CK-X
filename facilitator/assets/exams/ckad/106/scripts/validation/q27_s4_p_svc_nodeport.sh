#!/bin/bash
# Question 27 step 4: selector app = 'shop'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_svc_nodeport 4
