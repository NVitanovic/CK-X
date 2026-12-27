#!/bin/bash
# Question 10 step 1: pod/probe has an IP
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_query_ip 1
