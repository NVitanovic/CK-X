#!/bin/bash
# Question 12 — securityContext: runAsUser 30000, no privilege escalation  (ckad-trainer task q29)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" setup q29
