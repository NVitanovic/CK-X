#!/bin/bash
# Question 1 step 2: /opt/course/1/namespaces contains 'kube-public'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka01 2
