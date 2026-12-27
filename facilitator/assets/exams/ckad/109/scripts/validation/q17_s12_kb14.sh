#!/bin/bash
# Question 17 step 12: /opt/course/14/secret-handler-new.yaml contains 'SECRET1_USER'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb14 12
