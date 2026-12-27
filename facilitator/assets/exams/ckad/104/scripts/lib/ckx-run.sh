#!/bin/bash
# CK-X runtime for labs exported by ckad-trainer.sh: runs a question's setup or
# one verification step. ckad-trainer.sh is sourced as a library (nothing
# interactive starts); env.sh holds the lab's paths.
#   ckx-run.sh setup <task>     ckx-run.sh step <task> <n>     ckx-run.sh check <task>
CKX_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
set -a; . "$CKX_LIB/env.sh"; set +a
export KUBECONFIG="${KUBECONFIG:-/home/candidate/.kube/kubeconfig}"
CKAD_LIB_ONLY=1
. "$CKX_LIB/ckad-trainer.sh"
ckx_runtime "$@"
