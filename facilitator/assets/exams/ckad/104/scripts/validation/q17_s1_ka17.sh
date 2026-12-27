#!/bin/bash
# Question 17 step 1: /opt/course/17/test-init-container.yaml contains 'name: init-con'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka17 1
