#!/usr/bin/env bash
#
# ckad-trainer.sh v5 — split-screen CKAD exam simulator (tmux / Termux)
#
# The terminal is split in two (tmux):
#   question pane : task text, context, hint, reference solution, check results
#   console pane  : a real bash shell with k / $do / $now, kubectl completion and
#                   the trainer commands (check, hint, sol, next, prev, goto, ...)
#   status bar    : task number, task timer vs target, exam countdown, score
#
# Two modes, chosen at the start and never mixed in one session:
#   EXAM TRAINER (default) — exam-style questions from four sources:
#     pdf     q01-q33  CKAD exam PDF: every hands-on scenario (Part 2 Q1-Q33;
#                      Part 1 Q1-Q20 are the same, Part 1 Q20 repeats Q18)
#     drills  d01-d15  drills built from the 76 short questions of Part 1
#     a       ka01-ka17  Killer.sh CKAD Simulator A 2026
#     b       kb01-kb17  Killer.sh CKAD Simulator B 2026
#     Mix them freely (custom tests, categories); optional exam mode (--exam):
#     no check/hint/sol, countdown, 'grade' at the end.
#   IMPERATIVE PRACTICE (--practice) — 52 fast kubectl tasks (p_*) from the
#     original ckad-practice.sh; auto-checked after every command ('auto' toggles)
#
# Usage:
#   ./ckad-trainer.sh                  menu (choose the mode)
#   ./ckad-trainer.sh -K a --exam      Killer.sh Simulator A exactly: all 17 in
#                                      order, 120 min, no hints, graded (-K b: B)
#   ./ckad-trainer.sh -K b             Simulator B in order with check/hint/sol
#   ./ckad-trainer.sh -x               the 33 PDF scenarios
#   ./ckad-trainer.sh -d               the 15 PDF drills
#   ./ckad-trainer.sh -r 15            15 random PDF scenarios
#   ./ckad-trainer.sh --from pdf,a,b -r 20 --exam --minutes 90
#                                      custom test mixed from PDF + Killer A + B
#   ./ckad-trainer.sh -c deployments   one category from all sources
#   ./ckad-trainer.sh --from a,b -c storage,config   categories from Killer only
#   ./ckad-trainer.sh -a               every exam question (or --from ... -a)
#   ./ckad-trainer.sh -t q01,ka13,kb04 specific questions
#   ./ckad-trainer.sh --practice       imperative practice menu
#   ./ckad-trainer.sh -P -r 10         10 random practice tasks (-a all, -c rbac)
#   ./ckad-trainer.sh -t pod_run,dep_scale   specific practice tasks
#   ./ckad-trainer.sh -l               list all questions and tasks
#   (sources for --from: pdf, drills, a, b, killer = a,b, all)
#   ./ckad-trainer.sh --version        print the version
#   ./ckad-trainer.sh -s               stats (best / average times)
#   ./ckad-trainer.sh --attach         re-attach a running session
#   ./ckad-trainer.sh --setup-kind     create Kind cluster + contexts + metrics-server
#   (the exam contexts k8s, nk8s, dk8s, sk8s are created automatically as
#    aliases of your current context, so use-context works like in the exam)
#   ./ckad-trainer.sh --termux-setup   install Termux packages
#   ./ckad-trainer.sh --cleanup        delete everything the trainer created
#   ./ckad-trainer.sh --export-ckx ~/CK-X   write every question set as labs
#                                      for the CK-X simulator (sailor-sh/CK-X):
#                                      PDF 1+2, drills, Killer.sh A, B, imperative,
#                                      random mixes A+B, PDF+A, PDF+B
#                                      (--seed N: other mixes, --mix-size N|all)
#
# Layout options (combine with the above):
#   --left-right | --top-bottom | --layout auto|left-right|top-bottom | --no-tmux
#
# Environment:
#   CKAD_WORKDIR        work dir, plays the exam's ~ (default $HOME/ckad-exam-work)
#                       emptied at every new session; --attach keeps it
#   CKAD_EXAM_DIR       plays the exam's /opt (default $CKAD_WORKDIR/opt)
#   CKAD_RESULTS        stats CSV (default $HOME/.ckad_exam_results.csv)
#   CKAD_LAYOUT         auto | top-bottom | left-right (default auto)
#   CKAD_QUESTION_SIZE  question pane size in % (default 33 left-right, 40 top-bottom)
#                       'x' (or prefix + e) expands / collapses the question pane
#   CKAD_EXAM_MINUTES   exam length (default: 120, or the sum of targets if smaller;
#                       --minutes N does the same; Killer.sh A/B default to 120)
#   CKAD_AUTO_CONTEXT=1 switch kubectl context automatically (default: you do it)
#   CKAD_IMG_BUSYBOX    busybox image (default busybox:1.36)
#   CKAD_IMG_KUBECTL    kubectl image for q22 (default registry.k8s.io/kubectl:v1.31.0)
#   CKAD_AUTOCHECK=0    practice mode: start with auto-check off
#   CKAD_MOUSE=on       start with tmux mouse mode (wheel scroll, click panes).
#                       Default off: your terminal keeps the mouse, so its normal
#                       copy/paste (select, right-click, Cmd+V...) works. The
#                       console command 'mouse' switches for the current session.

set -o pipefail

if (( BASH_VERSINFO[0] < 4 )); then
  echo "bash >= 4 is required (macOS: brew install bash)." >&2; exit 1
fi

SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
WORKDIR="${CKAD_WORKDIR:-$HOME/ckad-exam-work}"
EXAM_HOME="$WORKDIR"                               # the exam's ~
EXAM_DIR="${CKAD_EXAM_DIR:-$WORKDIR/opt}"          # the exam's /opt
DRILL_DIR="$EXAM_DIR/drills"
STATE_DIR="${CKAD_STATE_DIR:-$WORKDIR/.state}"
RESULTS_FILE="${CKAD_RESULTS:-$HOME/.ckad_exam_results.csv}"
LAYOUT="${CKAD_LAYOUT:-auto}"
QUESTION_SIZE="${CKAD_QUESTION_SIZE:-}"
EXAM_MODE="${CKAD_EXAM_MODE:-0}"
EXAM_MINUTES="${CKAD_EXAM_MINUTES:-}"
AUTO_CONTEXT="${CKAD_AUTO_CONTEXT:-0}"
IMG_BUSYBOX="${CKAD_IMG_BUSYBOX:-busybox:1.36}"
IMG_KUBECTL="${CKAD_IMG_KUBECTL:-registry.k8s.io/kubectl:v1.31.0}"
MOUSE_MODE="${CKAD_MOUSE:-off}"    # off: the terminal owns the mouse (its copy/paste works)
TMUX_SESSION="ckad-trainer"
TMUX_SOCKET="ckad-trainer"     # private tmux server: never touches your own tmux
PASS_MARK=66
VERSION=5
tm() { tmux -L "$TMUX_SOCKET" "$@"; }

if [[ -z "${NO_COLOR:-}" ]] && { [[ -t 1 ]] || [[ "${FORCE_COLOR:-0}" == 1 ]]; }; then
  RED=$'\e[31m'; GRN=$'\e[32m'; YLW=$'\e[33m'; BLU=$'\e[34m'; CYN=$'\e[36m'
  MAG=$'\e[35m'; BLD=$'\e[1m'; DIM=$'\e[2m'; RST=$'\e[0m'
else
  RED=""; GRN=""; YLW=""; BLU=""; CYN=""; MAG=""; BLD=""; DIM=""; RST=""
fi

# ---------------------------------------------------------------------------
# Task registry
#   add <id> <category> <target_s> <context> <title> <hint> <pdf source>
# Each task implements q_<id> (question), v_<id> (verify), s_<id> (solution)
# and optionally setup_<id> and clean_<id>.
# (older versions stored tasks as '|'-separated strings, which truncated hints that
#  contain a pipe — associative arrays avoid that.)
# ---------------------------------------------------------------------------
declare -a TASK_IDS=()
declare -A T_CAT=() T_TGT=() T_CTX=() T_TITLE=() T_HINT=() T_SRC=()
add() {
  TASK_IDS+=("$1")
  T_CAT[$1]="$2"; T_TGT[$1]="$3"; T_CTX[$1]="$4"
  T_TITLE[$1]="$5"; T_HINT[$1]="$6"; T_SRC[$1]="${7:-}"
}
has_task()   { [[ -n "${T_CAT[$1]+x}" ]]; }
categories() { local id; for id in "${TASK_IDS[@]}"; do echo "${T_CAT[$id]}"; done | awk '!seen[$0]++'; }

# ---------------------------------------------------------------------------
# Verification helpers
# ---------------------------------------------------------------------------
_FAILED=0; _OKS=0; _BADS=0
PC='.spec.containers[0]'
DC='.spec.template.spec.containers[0]'
CC='.spec.jobTemplate.spec.template.spec.containers[0]'

ok()   { printf '  %s✔%s %s\n' "$GRN" "$RST" "$*"; _OKS=$((_OKS + 1)); }
bad()  { printf '  %s✘%s %s\n' "$RED" "$RST" "$*"; _FAILED=1; _BADS=$((_BADS + 1)); }
info() { printf '  %s•%s %s\n' "$DIM" "$RST" "$*"; }
warn() { printf '%s! %s%s\n' "$YLW" "$*" "$RST" >&2; }
die()  { printf '%sError:%s %s\n' "$RED" "$RST" "$*" >&2; exit 1; }

jp()   { kubectl -n "$1" get "$2" -o jsonpath="$3" 2>/dev/null; }
jpc()  { kubectl get "$1" -o jsonpath="$2" 2>/dev/null; }
gt()   { kubectl -n "$1" get "$2" -o go-template="$3" 2>/dev/null; }
# label values via go-template: safe for keys with '-' or '.'
lbl()  { gt "$1" "$2" "{{with .metadata.labels}}{{with index . \"$3\"}}{{.}}{{end}}{{end}}"; }
tlbl() { gt "$1" "$2" "{{with .spec.template.metadata.labels}}{{with index . \"$3\"}}{{.}}{{end}}{{end}}"; }
# field of a named container:  cjp ns res container '.image'   (pod) / cjpd for pod templates
cjp()  { jp "$1" "$2" "{.spec.containers[?(@.name==\"$3\")]$4}"; }
cjpd() { jp "$1" "$2" "{.spec.template.spec.containers[?(@.name==\"$3\")]$4}"; }
norm() { printf '%s' "$*" | tr -s '[:space:]' ' ' | sed -e 's/^ //' -e 's/ $//'; }
fileval() { [[ -f "$1" ]] && norm "$(cat "$1")"; }

exists_ns() { kubectl -n "$1" get "$2" >/dev/null 2>&1; }
expect_exists() {
  if exists_ns "$1" "$2"; then ok "$2 exists in namespace '$1'"
  else bad "$2 not found in namespace '$1'"; return 1; fi
}
expect_exists_cluster() {
  if kubectl get "$1" >/dev/null 2>&1; then ok "$1 exists"
  else bad "$1 not found"; return 1; fi
}
expect_eq()  { if [[ "$2" == "$3" ]]; then ok "$1 = '$3'"; else bad "$1: expected '$3', got '${2:-<empty>}'"; fi; }
expect_has() { if [[ "$2" == *"$3"* ]]; then ok "$1 contains '$3'"; else bad "$1: expected to contain '$3', got '${2:-<empty>}'"; fi; }
expect_set() { if [[ -n "$2" ]]; then ok "$1 is set ($2)"; else bad "$1 is not set"; fi; }
expect_running() {
  local p; p="$(jp "$1" "$2" '{.status.phase}')"
  if [[ "$p" == Running ]]; then ok "$2 is Running"
  else bad "$2 phase is '${p:-<none>}' (must be Running — image pull may still be in progress)"; fi
}
expect_file() {   # path [substring]
  if [[ ! -s "$1" ]]; then bad "$1 is missing or empty"; return 1; fi
  if [[ -n "${2:-}" ]]; then
    if grep -qiF -- "$2" "$1"; then ok "$(basename "$1") contains '$2'"
    else bad "$(basename "$1") does not contain '$2'"; return 1; fi
  else
    ok "$(basename "$1") exists and is not empty"
  fi
}
expect_file_not() {
  if grep -qF -- "$2" "$1" 2>/dev/null; then bad "$(basename "$1") must not contain '$2'"; else ok "$(basename "$1") does not contain '$2'"; fi
}
# service selector must match the deployment's pod template labels
expect_svc_selects() {   # ns svc deploy
  local sel k v tv match=1
  sel="$(gt "$1" "svc/$2" '{{range $k,$v := .spec.selector}}{{$k}}={{$v}}{{"\n"}}{{end}}')"
  if [[ -z "$sel" ]]; then bad "service $2 has no selector"; return; fi
  while IFS='=' read -r k v; do
    [[ -z "$k" ]] && continue
    tv="$(tlbl "$1" "deploy/$3" "$k")"
    [[ "$tv" == "$v" ]] || match=0
  done <<< "$sel"
  if (( match )); then ok "service $2 selects the pods of $3 ($(norm "$sel"))"
  else bad "service $2 selector ($(norm "$sel")) does not match the pod labels of $3"; fi
}

kdel() {   # ns res... : delete fast, ignore missing
  local ns="$1"; shift
  kubectl -n "$ns" delete "$@" --ignore-not-found --force --grace-period=0 --wait=true --timeout=40s >/dev/null 2>&1 || true
}
owned_ns() { [[ "$(kubectl get ns "$1" -o go-template='{{with .metadata.labels}}{{with index . "ckad-exam-trainer"}}{{.}}{{end}}{{end}}' 2>/dev/null)" == true ]]; }
ensure_ns() {
  kubectl get ns "$1" >/dev/null 2>&1 && return 0
  kubectl create ns "$1" >/dev/null 2>&1 && kubectl label ns "$1" ckad-exam-trainer=true --overwrite >/dev/null 2>&1
}
# Recreate a namespace from scratch — only if the trainer created it.
reset_ns() {
  local i
  if kubectl get ns "$1" >/dev/null 2>&1; then
    if owned_ns "$1"; then
      kubectl delete ns "$1" --wait=false >/dev/null 2>&1
      for ((i = 0; i < 90; i++)); do kubectl get ns "$1" >/dev/null 2>&1 || break; sleep 1; done
    else
      warn "namespace $1 exists and was not created by the trainer — leaving it, scenario may contain old objects"
    fi
  fi
  ensure_ns "$1"
}
first_worker() {
  local n
  n="$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)"
  [[ -n "$n" ]] || n="$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)"
  printf '%s' "$n"
}
wait_ready() {   # ns pod/name [timeout]
  kubectl -n "$1" wait --for=condition=Ready "$2" --timeout="${3:-90}s" >/dev/null 2>&1
}

fmt_time() { local s=${1:-0} sign=""; (( s < 0 )) && { sign="-"; s=$(( -s )); }; printf '%s%d:%02d' "$sign" $(( s / 60 )) $(( s % 60 )); }
fmt_hms()  { local s=${1:-0} sign=""; (( s < 0 )) && { sign="-"; s=$(( -s )); }; printf '%s%d:%02d:%02d' "$sign" $(( s / 3600 )) $(( s % 3600 / 60 )) $(( s % 60 )); }
pane_cols() {
  local c
  c="$(tput cols 2>/dev/null || echo "${COLUMNS:-60}")"
  (( c < 24 )) && c=24
  (( c > 76 )) && c=76
  printf '%d' "$c"
}
hr() { local line; printf -v line '%*s' "$(pane_cols)" ''; printf '%s%s%s\n' "$DIM" "${line// /─}" "$RST"; }
# Wrap question text to the pane width; continuation lines keep the indent of
# their bullet / numbered step instead of starting at column 0 (fold -s did).
wrap_text() {   # width
  awk -v w="$1" '
    function sp(n,  s) { s = ""; while (n-- > 0) s = s " "; return s }
    {
      line = $0
      if (length(line) <= w) { print line; next }
      match(line, /^ */); lead = RLENGTH; rest = substr(line, lead + 1); extra = 0
      if (rest ~ /^(•|\*|-) /) extra = (rest ~ /^• /) ? 2 : 2
      else if (match(rest, /^[0-9]+\. /)) extra = RLENGTH
      ind = sp(lead + extra); if (length(ind) > w / 2) ind = sp(4)
      while (length(line) > w) {
        cut = 0
        for (k = w + 1; k > length(ind) + 1; k--) if (substr(line, k, 1) == " ") { cut = k; break }
        if (cut) { print substr(line, 1, cut - 1); line = ind substr(line, cut + 1) }
        else     { print substr(line, 1, w);       line = ind substr(line, w + 1) }
      }
      print line
    }'
}

section_bar() {
  local w pad line
  w="$(pane_cols)"; pad=$(( w - ${#2} - 4 )); (( pad < 2 )) && pad=2
  printf -v line '%*s' "$pad" ''
  printf '%s━━ %s %s%s\n' "$1" "$2" "${line// /━}" "$RST"
}

###############################################################################
#                       TERMUX & KIND CLUSTER SETUP
###############################################################################
is_termux() { [[ -n "${TERMUX_VERSION:-}" ]] || [[ "${PREFIX:-}" == *com.termux* ]]; }

termux_setup() {
  echo "${BLD}=== Termux setup for the CKAD exam trainer ===${RST}"
  if ! is_termux; then
    warn "Not running inside Termux. On Debian/Ubuntu: sudo apt install -y tmux vim curl  (+ kubectl)"
    return 0
  fi
  pkg update -y && pkg install -y tmux kubectl openssh vim ncurses-utils coreutils procps
  mkdir -p "$HOME/.kube" "$WORKDIR" "$EXAM_DIR"
  cat <<EOF

${GRN}Termux packages installed.${RST}
Connect Termux to the Kind cluster running on your computer:
  1. On the computer:   ${CYN}./$(basename "$SCRIPT_PATH") --setup-kind${RST}
  2. Copy the kubeconfig it prints:
       ${CYN}scp user@<COMPUTER_IP>:~/.kube/kind-ckad-remote.yaml ~/.kube/config${RST}
     or, through an SSH tunnel (no LAN exposure):
       ${CYN}ssh -fNL 6443:127.0.0.1:6443 user@<COMPUTER_IP>${RST}
       and use the normal kind kubeconfig (server https://127.0.0.1:6443)
  3. Test:   ${CYN}kubectl get nodes${RST}
  4. Start:  ${CYN}./$(basename "$SCRIPT_PATH")${RST}   (rotate the phone: portrait = top/bottom split)
Tips: pinch to zoom the font; Ctrl-b z zooms the current pane; extra-keys row gives you Ctrl/Esc/Tab.
EOF
}

host_lan_ip() {
  local ip=""
  ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
  [[ -z "$ip" ]] && ip="$(ipconfig getifaddr en0 2>/dev/null)"
  [[ -z "$ip" ]] && ip="$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')"
  printf '%s' "${ip:-127.0.0.1}"
}

# The exam asks you to run 'kubectl config use-context k8s' (or nk8s, dk8s,
# sk8s) before each task, because it has several clusters. Here everything
# runs on one cluster, so the trainer creates these names automatically as
# aliases of your current context: same cluster, same user. Contexts that
# already exist with these names are left untouched.
EXAM_CONTEXTS=(k8s nk8s dk8s sk8s)
setup_exam_contexts() {   # [base context, default: the current one]
  local base="${1:-$(kubectl config current-context 2>/dev/null)}" cluster user ns ctx have made=()
  [[ -n "$base" ]] || { warn "no current kubectl context — exam contexts not created"; return 1; }
  have="$(kubectl config get-contexts -o name 2>/dev/null)"
  for ctx in "${EXAM_CONTEXTS[@]}"; do grep -qx -- "$ctx" <<< "$have" || made+=("$ctx"); done
  (( ${#made[@]} )) || return 0
  cluster="$(kubectl config view -o jsonpath="{.contexts[?(@.name==\"$base\")].context.cluster}" 2>/dev/null)"
  user="$(kubectl config view -o jsonpath="{.contexts[?(@.name==\"$base\")].context.user}" 2>/dev/null)"
  ns="$(kubectl config view -o jsonpath="{.contexts[?(@.name==\"$base\")].context.namespace}" 2>/dev/null)"
  [[ -n "$cluster" && -n "$user" ]] || { warn "context '$base' not found in your kubeconfig — exam contexts not created"; return 1; }
  for ctx in "${made[@]}"; do
    kubectl config set-context "$ctx" --cluster="$cluster" --user="$user" ${ns:+--namespace="$ns"} >/dev/null \
      || { warn "could not create context $ctx"; return 1; }
  done
  printf '%s✔ Added kubectl contexts %s%s — aliases of %s (same cluster), so "kubectl config use-context k8s" works like in the exam.\n' \
    "$GRN" "${made[*]}" "$RST" "$base"
}

setup_kind_cluster() {
  echo "${BLD}=== Local Kind cluster 'ckad-exam' ===${RST}"
  command -v kind    >/dev/null 2>&1 || die "kind not found — https://kind.sigs.k8s.io/"
  command -v docker  >/dev/null 2>&1 || die "docker not found."
  command -v kubectl >/dev/null 2>&1 || die "kubectl not found."

  local cluster_name="ckad-exam" host_ip base_ctx cluster_ref user_ref ctx
  host_ip="$(host_lan_ip)"
  mkdir -p "$WORKDIR" "$EXAM_DIR/KDSP00101/data"

  if kind get clusters 2>/dev/null | grep -qx "$cluster_name"; then
    warn "Kind cluster '$cluster_name' already exists — reusing it."
  else
    # certSANs adds the LAN IP to the API server certificate, so a phone on the
    # same network can connect without insecure-skip-tls-verify.
    cat > "$WORKDIR/kind-config.yaml" <<EOF
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
networking:
  apiServerAddress: "0.0.0.0"
  apiServerPort: 6443
kubeadmConfigPatches:
- |
  kind: ClusterConfiguration
  apiServer:
    certSANs:
    - "$host_ip"
    - "127.0.0.1"
    - "localhost"
nodes:
- role: control-plane
  extraMounts:
  - hostPath: $EXAM_DIR/KDSP00101/data
    containerPath: /opt/KDSP00101/data
- role: worker
  extraMounts:
  - hostPath: $EXAM_DIR/KDSP00101/data
    containerPath: /opt/KDSP00101/data
EOF
    kind create cluster --name "$cluster_name" --config "$WORKDIR/kind-config.yaml" || die "kind create cluster failed"
  fi

  # The exam's contexts (k8s, nk8s, dk8s, sk8s) all point at the kind cluster.
  base_ctx="kind-$cluster_name"
  cluster_ref="$(kubectl config view -o jsonpath="{.contexts[?(@.name==\"$base_ctx\")].context.cluster}")"
  user_ref="$(kubectl config view -o jsonpath="{.contexts[?(@.name==\"$base_ctx\")].context.user}")"
  setup_exam_contexts "$base_ctx" >/dev/null || die "could not create the exam contexts"
  kubectl config use-context k8s >/dev/null

  echo "Installing metrics-server (q08, d14 use 'kubectl top')..."
  kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml >/dev/null 2>&1 \
    || warn "metrics-server install failed — q08/d14 need it"
  kubectl -n kube-system patch deployment metrics-server --type=json \
    -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]' >/dev/null 2>&1 || true

  mkdir -p "$HOME/.kube"
  kubectl config view --raw --flatten --minify --context k8s > "$HOME/.kube/kind-ckad-remote.yaml"
  # rename the minified context back so all four exam contexts exist on the phone too
  sed -i.bak -e "s#https://0.0.0.0:6443#https://${host_ip}:6443#g" \
             -e "s#https://127.0.0.1:6443#https://${host_ip}:6443#g" "$HOME/.kube/kind-ckad-remote.yaml" 2>/dev/null
  rm -f "$HOME/.kube/kind-ckad-remote.yaml.bak"
  {
    for ctx in nk8s dk8s sk8s; do
      printf -- '- context:\n    cluster: %s\n    user: %s\n  name: %s\n' "$cluster_ref" "$user_ref" "$ctx"
    done
  } > "$WORKDIR/.extra-contexts"
  awk -v f="$WORKDIR/.extra-contexts" '
    /^contexts:/ { print; while ((getline line < f) > 0) print line; next } { print }' \
    "$HOME/.kube/kind-ckad-remote.yaml" > "$HOME/.kube/kind-ckad-remote.yaml.tmp" \
    && mv "$HOME/.kube/kind-ckad-remote.yaml.tmp" "$HOME/.kube/kind-ckad-remote.yaml"
  rm -f "$WORKDIR/.extra-contexts"

  cat <<EOF

${GRN}✔ Kind cluster '$cluster_name' is ready.${RST}
  Contexts: ${CYN}k8s nk8s dk8s sk8s${RST} (current: k8s)
  Kubeconfig for the phone: ${CYN}$HOME/.kube/kind-ckad-remote.yaml${RST} (server https://${host_ip}:6443)
    scp $(whoami)@${host_ip}:~/.kube/kind-ckad-remote.yaml ~/.kube/config
  Nodes share ${CYN}$EXAM_DIR/KDSP00101/data${RST} as /opt/KDSP00101/data (used by q18).
EOF
}

###############################################################################
#              EXAM SCENARIOS q01-q33  (PDF Part 2 Q1-Q33)
#  The exam uses lfccncf/* images; they may not pull outside the exam, so the
#  checks also accept the upstream image (redis:3.2, nginx:1.13.7, ...).
###############################################################################

# --- Q01 --------------------------------------------------------------------
add q01 pods 90 k8s "Redis cache pod in the web namespace" \
  "k run cache --image=lfccncf/redis:3.2 --port=6379 -n web   (use redis:3.2 if lfccncf/* doesn't pull)" \
  "Part 1 Q1 / Part 2 Q1"
setup_q01() { ensure_ns web; kdel web pod/cache; }
q_q01() { cat <<EOF
Context: a web application needs a specific redis version as a cache.

Create a pod and leave it running:
  • namespace: web (already exists)
  • name:      cache
  • image:     lfccncf/redis with tag 3.2   (redis:3.2 accepted)
  • expose port 6379
EOF
}
v_q01() {
  expect_exists web pod/cache || return
  expect_has "image" "$(jp web pod/cache "{$PC.image}")" "redis:3.2"
  expect_eq "containerPort" "$(jp web pod/cache "{$PC.ports[0].containerPort}")" "6379"
  expect_running web pod/cache
}
s_q01() { echo "k run cache --image=lfccncf/redis:3.2 --port=6379 -n web"; }

# --- Q02 --------------------------------------------------------------------
add q02 config 150 k8s "Secret consumed as a pod env var" \
  'k create secret generic ... --from-literal; k run ... $do > p.yaml; add env[].valueFrom.secretKeyRef' \
  "Part 1 Q2 / Part 2 Q2"
setup_q02() { kdel default pod/nginx-secret secret/another-secret; }
q_q02() { cat <<EOF
Create a secret and consume it in a pod through an environment variable.
  • secret 'another-secret' (namespace default) with key1=value4
  • pod 'nginx-secret', image nginx
  • env var COOL_VARIABLE = value of key 'key1' of that secret
EOF
}
v_q02() {
  expect_exists default secret/another-secret || return
  expect_eq "secret key1" "$(jp default secret/another-secret '{.data.key1}' | base64 -d 2>/dev/null)" "value4"
  expect_exists default pod/nginx-secret || return
  expect_has "image" "$(jp default pod/nginx-secret "{$PC.image}")" "nginx"
  expect_eq "COOL_VARIABLE secretKeyRef.name" "$(jp default pod/nginx-secret "{$PC.env[?(@.name==\"COOL_VARIABLE\")].valueFrom.secretKeyRef.name}")" "another-secret"
  expect_eq "COOL_VARIABLE secretKeyRef.key"  "$(jp default pod/nginx-secret "{$PC.env[?(@.name==\"COOL_VARIABLE\")].valueFrom.secretKeyRef.key}")" "key1"
}
s_q02() { cat <<'EOF'
k create secret generic another-secret --from-literal=key1=value4
k run nginx-secret --image=nginx $do > nginx-secret.yaml
vi nginx-secret.yaml      # add under the container:
    env:
    - name: COOL_VARIABLE
      valueFrom:
        secretKeyRef:
          name: another-secret
          key: key1
k apply -f nginx-secret.yaml
EOF
}

# --- Q03 --------------------------------------------------------------------
add q03 pods 120 k8s "Pod with CPU and memory requests" \
  'k run ... $do > p.yaml, add resources.requests (or: --overrides)' \
  "Part 1 Q3 / Part 2 Q3"
setup_q03() { ensure_ns pod-resources; kdel pod-resources pod/nginx-resources; }
q_q03() { cat <<EOF
Create a pod that requests CPU and memory so it is scheduled on a node with
those resources available:
  • name:      nginx-resources
  • namespace: pod-resources (already exists)
  • image:     nginx
  • requests:  at least 200m CPU and 1Gi memory
EOF
}
v_q03() {
  expect_exists pod-resources pod/nginx-resources || return
  expect_has "image" "$(jp pod-resources pod/nginx-resources "{$PC.image}")" "nginx"
  expect_eq "requests.cpu"    "$(jp pod-resources pod/nginx-resources "{$PC.resources.requests.cpu}")" "200m"
  expect_eq "requests.memory" "$(jp pod-resources pod/nginx-resources "{$PC.resources.requests.memory}")" "1Gi"
}
s_q03() { cat <<'EOF'
k run nginx-resources --image=nginx -n pod-resources $do > nr.yaml
vi nr.yaml   # under the container:
    resources:
      requests:
        cpu: 200m
        memory: 1Gi
k apply -f nr.yaml
EOF
}

# --- Q04 --------------------------------------------------------------------
add q04 config 150 k8s "ConfigMap mounted as a volume" \
  "k create cm ... --from-literal; pod yaml with spec.volumes[].configMap + volumeMounts" \
  "Part 1 Q4 / Part 2 Q4"
setup_q04() { kdel default pod/nginx-configmap cm/another-config; }
q_q04() { cat <<EOF
Create a ConfigMap and consume it in a pod through a volume mount:
  • ConfigMap 'another-config' with key4=value3
  • pod 'nginx-configmap', single container, image nginx
  • mount the ConfigMap under the directory /also/a/path
EOF
}
v_q04() {
  expect_exists default cm/another-config || return
  expect_eq "cm key4" "$(jp default cm/another-config '{.data.key4}')" "value3"
  expect_exists default pod/nginx-configmap || return
  expect_has "volume configMap" "$(jp default pod/nginx-configmap '{.spec.volumes[*].configMap.name}')" "another-config"
  expect_has "mountPath" "$(jp default pod/nginx-configmap "{$PC.volumeMounts[*].mountPath}")" "/also/a/path"
}
s_q04() { cat <<'EOF'
k create cm another-config --from-literal=key4=value3
k run nginx-configmap --image=nginx $do > ncm.yaml
vi ncm.yaml
  spec:
    volumes:
    - name: cfg
      configMap:
        name: another-config
    containers:
    - name: nginx-configmap
      image: nginx
      volumeMounts:
      - name: cfg
        mountPath: /also/a/path
k apply -f ncm.yaml
EOF
}

# --- Q05 --------------------------------------------------------------------
add q05 rbac 60 k8s "Run a deployment as a ServiceAccount" \
  "k set serviceaccount deploy NAME SA -n NS" \
  "Part 1 Q5 / Part 2 Q5"
setup_q05() {
  ensure_ns production
  kubectl -n production create sa restrictedservice >/dev/null 2>&1 || true
  kdel production deploy/app-a
  kubectl -n production create deploy app-a --image=nginx:alpine --replicas=2 >/dev/null 2>&1
}
q_q05() { cat <<EOF
Your application's namespace requires a specific service account.

Update deployment 'app-a' in namespace 'production' to run as the
'restrictedservice' service account (it already exists).
EOF
}
v_q05() {
  expect_exists production deploy/app-a || return
  expect_eq "serviceAccountName" "$(jp production deploy/app-a '{.spec.template.spec.serviceAccountName}')" "restrictedservice"
}
s_q05() { echo "k set sa deploy app-a restrictedservice -n production"; }

# --- Q06 --------------------------------------------------------------------
add q06 probes 180 k8s "Liveness and readiness probes on a running pod" \
  "Probes can't be changed on a running pod: k get pod -o yaml > f, edit, k replace --force -f f" \
  "Part 1 Q6 / Part 2 Q6"
setup_q06() {
  kdel default pod/probe-pod svc/probe-pod
  # small busybox web server: /healthz and /started return 200 on port 8080
  kubectl apply -f - >/dev/null 2>&1 <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: probe-pod
  labels: {app: probe-pod}
spec:
  containers:
  - name: probe-pod
    image: $IMG_BUSYBOX
    command: ["sh", "-c", "mkdir -p /www && echo ok > /www/healthz && echo ok > /www/started && exec httpd -f -p 8080 -h /www"]
    ports:
    - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: probe-pod
spec:
  selector: {app: probe-pod}
  ports:
  - port: 8080
    targetPort: 8080
YAML
}
q_q06() { cat <<EOF
A pod is running but not responding. Kubernetes must restart the pod when
/healthz returns HTTP 500, and the service 'probe-pod' must never send
traffic to the pod while it is failing.

  • /started returns 200 when the app can accept traffic (500 = still
    initialising)
  • /healthz returns 200 while the app works (500 = no longer responsive)
  • configure the running pod 'probe-pod' (namespace default) to use these
    endpoints; the probes use port 8080
EOF
}
v_q06() {
  expect_exists default pod/probe-pod || return
  expect_eq "readinessProbe path" "$(jp default pod/probe-pod "{$PC.readinessProbe.httpGet.path}")" "/started"
  expect_eq "readinessProbe port" "$(jp default pod/probe-pod "{$PC.readinessProbe.httpGet.port}")" "8080"
  expect_eq "livenessProbe path"  "$(jp default pod/probe-pod "{$PC.livenessProbe.httpGet.path}")" "/healthz"
  expect_eq "livenessProbe port"  "$(jp default pod/probe-pod "{$PC.livenessProbe.httpGet.port}")" "8080"
}
s_q06() { cat <<'EOF'
k get pod probe-pod -o yaml > probe-pod.yaml
vi probe-pod.yaml     # under the container:
    readinessProbe:
      httpGet: {path: /started, port: 8080}
    livenessProbe:
      httpGet: {path: /healthz, port: 8080}
k replace --force -f probe-pod.yaml
# (k edit pod probe-pod also works: it refuses to save, keeps a copy in
#  /tmp/kubectl-edit-*.yaml -> k replace --force -f that file)
EOF
}

# --- Q07 --------------------------------------------------------------------
add q07 observability 90 k8s "Deploy a pod from YAML and save its logs" \
  "k apply -f FILE; k logs counter > FILE" \
  "Part 1 Q7 / Part 2 Q7"
setup_q07() {
  mkdir -p "$EXAM_DIR/KDOB00201"
  : > "$EXAM_DIR/KDOB00201/log_Output.txt"
  kdel default pod/counter
  cat > "$EXAM_DIR/KDOB00201/counter.yaml" <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: counter
spec:
  containers:
  - name: counter
    image: $IMG_BUSYBOX
    args: ["/bin/sh", "-c", "i=1; while true; do echo \"\$i: \$(date) ckad-log\"; i=\$((i+1)); sleep 2; done"]
YAML
}
q_q07() { cat <<EOF
You sometimes need to save a pod's logs to a file for analysis.
  • deploy the 'counter' pod using the spec file
      $EXAM_DIR/KDOB00201/counter.yaml
  • store all currently available logs of the running pod in
      $EXAM_DIR/KDOB00201/log_Output.txt  (already created)
EOF
}
v_q07() {
  expect_exists default pod/counter || return
  expect_file "$EXAM_DIR/KDOB00201/log_Output.txt" "ckad-log"
}
s_q07() { cat <<EOF
k apply -f $EXAM_DIR/KDOB00201/counter.yaml
k get pod counter            # wait for Running
k logs counter > $EXAM_DIR/KDOB00201/log_Output.txt
EOF
}

# --- Q08 --------------------------------------------------------------------
add q08 observability 90 k8s "Pod with the highest CPU usage (kubectl top)" \
  "k top pod -n cpu-stress --sort-by=cpu  (needs metrics-server; first values appear after ~60s)" \
  "Part 1 Q8 / Part 2 Q8"
setup_q08() {
  mkdir -p "$EXAM_DIR/KDOB00301"
  : > "$EXAM_DIR/KDOB00301/pod.txt"
  ensure_ns cpu-stress
  kubectl -n cpu-stress delete pod --all --force --grace-period=0 >/dev/null 2>&1 || true
  local n
  for n in ab2d3a kipb9a; do
    kubectl -n cpu-stress run "max-load-$n" --image="$IMG_BUSYBOX" -- sleep 86400 >/dev/null 2>&1
  done
  # the CPU burner is capped at 200m so it doesn't heat up your laptop/phone
  kubectl -n cpu-stress apply -f - >/dev/null 2>&1 <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: max-load-98b9se
spec:
  containers:
  - name: load
    image: $IMG_BUSYBOX
    command: ["sh", "-c", "while true; do :; done"]
    resources:
      limits: {cpu: 200m}
YAML
}
clean_q08() { kdel cpu-stress pod/max-load-98b9se; }
q_q08() { cat <<EOF
From the pods running in namespace 'cpu-stress', write the NAME ONLY of the
pod consuming the most CPU to
    $EXAM_DIR/KDOB00301/pod.txt   (already created)
EOF
}
v_q08() { expect_eq "pod.txt" "$(fileval "$EXAM_DIR/KDOB00301/pod.txt")" "max-load-98b9se"; }
s_q08() { cat <<EOF
k top pod -n cpu-stress --sort-by=cpu
echo max-load-98b9se > $EXAM_DIR/KDOB00301/pod.txt
# one-liner:
k top pod -n cpu-stress --sort-by=cpu --no-headers | head -1 | awk '{print \$1}' > $EXAM_DIR/KDOB00301/pod.txt
EOF
}

# --- Q09 --------------------------------------------------------------------
add q09 pods 180 k8s "Pod manifest with args, JSON output" \
  'k run app1 --image=lfccncf/arg-output $do -- -lines 56 -F > pod1.yml, rename container; k get pod app1 -o json > out1.json' \
  "Part 1 Q9 / Part 2 Q9"
setup_q09() {
  mkdir -p "$EXAM_DIR/KDPD00101"
  : > "$EXAM_DIR/KDPD00101/pod1.yml"; : > "$EXAM_DIR/KDPD00101/out1.json"
  kdel default pod/app1
}
q_q09() { cat <<EOF
  • create a YAML pod manifest $EXAM_DIR/KDPD00101/pod1.yml for
      - pod name       app1
      - container name app1cont
      - image          lfccncf/arg-output
      - command line arguments: -lines 56 -F   (args, not command)
  • create the pod with kubectl using that file
  • when the pod is running, write summary data about the pod in JSON
    format to $EXAM_DIR/KDPD00101/out1.json
  All files already exist (empty).
EOF
}
v_q09() {
  expect_file "$EXAM_DIR/KDPD00101/pod1.yml" "app1cont"
  expect_exists default pod/app1 || return
  expect_eq "container name" "$(jp default pod/app1 "{$PC.name}")" "app1cont"
  expect_eq "args" "$(jp default pod/app1 "{$PC.args[*]}")" "-lines 56 -F"
  expect_file "$EXAM_DIR/KDPD00101/out1.json" '"name": "app1"'
  if grep -q '"kind": "Pod"' "$EXAM_DIR/KDPD00101/out1.json" 2>/dev/null; then ok "out1.json is JSON pod output"
  else bad "out1.json is not 'kubectl get pod app1 -o json' output"; fi
}
s_q09() { cat <<EOF
k run app1 --image=lfccncf/arg-output \$do -- -lines 56 -F > $EXAM_DIR/KDPD00101/pod1.yml
vi $EXAM_DIR/KDPD00101/pod1.yml        # change container name to app1cont
k create -f $EXAM_DIR/KDPD00101/pod1.yml
k get pod app1 -o json > $EXAM_DIR/KDPD00101/out1.json
EOF
}

# --- Q10 --------------------------------------------------------------------
add q10 deployments 150 k8s "Deployment with env var and container port" \
  'k create deploy ... --replicas=4 --port=8080 -n kdpd00201 $do > d.yaml, add env' \
  "Part 1 Q10 / Part 2 Q10"
setup_q10() { ensure_ns kdpd00201; kdel kdpd00201 deploy/frontend; }
q_q10() { cat <<EOF
Create a deployment for running nginx:
  • namespace kdpd00201 (already exists)
  • name 'frontend', 4 replicas
  • image lfccncf/nginx:1.13.7   (nginx:1.13.7 accepted)
  • env variable NGINX_PORT=8080 and expose that port on the container
EOF
}
v_q10() {
  expect_exists kdpd00201 deploy/frontend || return
  expect_eq "replicas" "$(jp kdpd00201 deploy/frontend '{.spec.replicas}')" "4"
  expect_has "image" "$(jp kdpd00201 deploy/frontend "{$DC.image}")" "nginx:1.13.7"
  expect_eq "env NGINX_PORT" "$(jp kdpd00201 deploy/frontend "{$DC.env[?(@.name==\"NGINX_PORT\")].value}")" "8080"
  expect_eq "containerPort" "$(jp kdpd00201 deploy/frontend "{$DC.ports[0].containerPort}")" "8080"
}
s_q10() { cat <<'EOF'
k create deploy frontend --image=lfccncf/nginx:1.13.7 --replicas=4 --port=8080 -n kdpd00201 $do > frontend.yaml
vi frontend.yaml    # under the container:
        env:
        - name: NGINX_PORT
          value: "8080"
k apply -f frontend.yaml
# or: k create deploy ... -n kdpd00201 && k set env deploy/frontend NGINX_PORT=8080 -n kdpd00201
EOF
}

# --- Q11 --------------------------------------------------------------------
add q11 deployments 180 k8s "RollingUpdate strategy, update and rollback" \
  "k edit / k patch the strategy, k set image, k rollout status, k rollout undo" \
  "Part 1 Q11 / Part 2 Q11"
setup_q11() {
  reset_ns kdpd00202
  kubectl -n kdpd00202 create deploy app --image=nginx:1.12 --replicas=3 >/dev/null 2>&1
  kubectl -n kdpd00202 rollout status deploy/app --timeout=60s >/dev/null 2>&1 || true
}
q_q11() { cat <<EOF
Deployment 'app' in namespace kdpd00202 runs lfccncf/nginx:1.12 (here nginx:1.12):
  1. set its rolling update strategy to maxSurge 5% and maxUnavailable 2%
  2. perform a rolling update changing the image version to 1.13
  3. roll the 'app' deployment back to the previous version
(The PDF's Part 1 text says 'web1' in step 2 — a typo, it's 'app'.)
EOF
}
v_q11() {
  local rev
  expect_exists kdpd00202 deploy/app || return
  expect_eq "maxSurge"       "$(jp kdpd00202 deploy/app '{.spec.strategy.rollingUpdate.maxSurge}')" "5%"
  expect_eq "maxUnavailable" "$(jp kdpd00202 deploy/app '{.spec.strategy.rollingUpdate.maxUnavailable}')" "2%"
  expect_has "image after rollback" "$(jp kdpd00202 deploy/app "{$DC.image}")" "1.12"
  rev="$(jp kdpd00202 deploy/app '{.metadata.annotations.deployment\.kubernetes\.io/revision}')"
  if [[ "$rev" =~ ^[0-9]+$ ]] && (( rev >= 3 )); then ok "revision $rev (update + rollback happened)"
  else bad "revision is '${rev:-?}', expected >= 3 after update and rollback"; fi
}
s_q11() { cat <<'EOF'
k patch deploy app -n kdpd00202 -p '{"spec":{"strategy":{"rollingUpdate":{"maxSurge":"5%","maxUnavailable":"2%"}}}}'
k set image deploy/app nginx=nginx:1.13 -n kdpd00202
k rollout status deploy/app -n kdpd00202
k rollout undo deploy/app -n kdpd00202
EOF
}

# --- Q12 --------------------------------------------------------------------
add q12 services 150 k8s "Scale, add a pod template label, NodePort service" \
  "k edit deploy (template label + replicas) or k scale; k expose deploy --type=NodePort --port=8080 --name=cherry" \
  "Part 1 Q12 / Part 2 Q12"
setup_q12() {
  reset_ns kdsn00101
  kubectl -n kdsn00101 create deploy kdsn00101-deployment --image=nginx:alpine --replicas=1 --port=80 >/dev/null 2>&1
}
q_q12() { cat <<EOF
Deployment 'kdsn00101-deployment' runs in namespace kdsn00101. Edit it to:
  • add the label func=webFrontEnd to the pod template metadata
  • have 4 replicas
Then create a service in namespace kdsn00101 that:
  • exposes the service on TCP port 8080
  • is mapped to the pods defined by kdsn00101-deployment
  • is of type NodePort and is named 'cherry'
EOF
}
v_q12() {
  expect_exists kdsn00101 deploy/kdsn00101-deployment || return
  expect_eq "replicas" "$(jp kdsn00101 deploy/kdsn00101-deployment '{.spec.replicas}')" "4"
  expect_eq "template label func" "$(tlbl kdsn00101 deploy/kdsn00101-deployment func)" "webFrontEnd"
  expect_exists kdsn00101 svc/cherry || return
  expect_eq "service type" "$(jp kdsn00101 svc/cherry '{.spec.type}')" "NodePort"
  expect_eq "service port" "$(jp kdsn00101 svc/cherry '{.spec.ports[0].port}')" "8080"
  expect_svc_selects kdsn00101 cherry kdsn00101-deployment
}
s_q12() { cat <<'EOF'
k edit deploy kdsn00101-deployment -n kdsn00101
#   spec.replicas: 4
#   spec.template.metadata.labels: add  func: webFrontEnd
k expose deploy kdsn00101-deployment -n kdsn00101 --name=cherry --type=NodePort --port=8080 --target-port=80
EOF
}

# --- Q13 --------------------------------------------------------------------
add q13 multi-container 300 k8s "Ambassador container (HAProxy)" \
  "Service ports can't be strategic-merge patched to a new port: use k edit svc or a JSON patch. Pods are immutable: edit poller.yaml and k replace --force" \
  "Part 1 Q13 / Part 2 Q13"
setup_q13() {
  mkdir -p "$EXAM_DIR/KDMC00101"
  kdel default pod/poller svc/nginxsvc cm/haproxy-config deploy/nginxsvc
  # backend that nginxsvc points to
  kubectl create deploy nginxsvc --image=nginx:alpine >/dev/null 2>&1
  kubectl expose deploy nginxsvc --port=90 --target-port=80 >/dev/null 2>&1
  cat > "$EXAM_DIR/KDMC00101/haproxy.cfg" <<'CFG'
global
  maxconn 256
defaults
  mode http
  timeout connect 5s
  timeout client 50s
  timeout server 50s
frontend http-in
  bind *:90
  default_backend servers
backend servers
  server s1 nginxsvc:5050 maxconn 32
CFG
  cat > "$EXAM_DIR/KDMC00101/poller.yaml" <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: poller
spec:
  containers:
  - name: poller
    image: $IMG_BUSYBOX
    args: ["/bin/sh", "-c", "while true; do wget -qO- -T 3 http://nginxsvc:90 >/dev/null && echo ok || echo failed; sleep 5; done"]
YAML
  kubectl apply -f "$EXAM_DIR/KDMC00101/poller.yaml" >/dev/null 2>&1
}
q_q13() { cat <<EOF
A container in the 'poller' pod is hard-coded to connect to the nginxsvc
service on port 90. That port changes to 5050, so add an ambassador
container to the poller pod that adapts the connection.

  • update the nginxsvc service to serve on port 5050
  • add an HAProxy container named 'haproxy' bound to port 90 to the poller
    pod and deploy the enhanced pod. Use image haproxy and inject
      $EXAM_DIR/KDMC00101/haproxy.cfg
    with a ConfigMap named 'haproxy-config', mounted so the file is at
      /usr/local/etc/haproxy/haproxy.cfg
  • update the args of the poller container to connect to 'localhost'
    instead of 'nginxsvc'. Do NOT change the port (90) in poller's args.
  • the spec file of the original poller pod:
      $EXAM_DIR/KDMC00101/poller.yaml
EOF
}
v_q13() {
  expect_exists default svc/nginxsvc || return
  expect_has "nginxsvc ports" " $(jp default svc/nginxsvc '{.spec.ports[*].port}') " " 5050 "
  expect_exists default cm/haproxy-config || return
  expect_has "haproxy-config data" "$(jp default cm/haproxy-config '{.data}')" "haproxy.cfg"
  expect_exists default pod/poller || return
  expect_has "poller args" "$(cjp default pod/poller poller '.args[*]')" "localhost:90"
  expect_has "haproxy image" "$(cjp default pod/poller haproxy '.image')" "haproxy"
  expect_eq "haproxy containerPort" "$(cjp default pod/poller haproxy '.ports[0].containerPort')" "90"
  expect_has "haproxy mountPath" "$(cjp default pod/poller haproxy '.volumeMounts[*].mountPath')" "/usr/local/etc/haproxy"
  expect_has "volume from configMap" "$(jp default pod/poller '{.spec.volumes[*].configMap.name}')" "haproxy-config"
}
s_q13() { cat <<EOF
k patch svc nginxsvc --type=json -p '[{"op":"replace","path":"/spec/ports/0/port","value":5050}]'
#   (or k edit svc nginxsvc: port 90 -> 5050, keep targetPort 80)
k create cm haproxy-config --from-file=$EXAM_DIR/KDMC00101/haproxy.cfg
vi $EXAM_DIR/KDMC00101/poller.yaml
  spec:
    volumes:
    - name: cfg
      configMap:
        name: haproxy-config
    containers:
    - name: poller
      ...  args: [..., "... http://localhost:90 ..."]
    - name: haproxy
      image: haproxy
      ports:
      - containerPort: 90
      volumeMounts:
      - name: cfg
        mountPath: /usr/local/etc/haproxy
k replace --force -f $EXAM_DIR/KDMC00101/poller.yaml
# If haproxy can't bind port 90 as non-root on your cluster, add to the haproxy
# container: securityContext: {runAsUser: 0}  (not needed for the check)
EOF
}

# --- Q14 --------------------------------------------------------------------
add q14 jobs 150 k8s "CronJob that must finish within 22 seconds" \
  'k create cronjob hello --image=busybox --schedule="*/1 * * * *" $do -- date > periodic.yaml; add activeDeadlineSeconds under jobTemplate.spec' \
  "Part 1 Q14 / Part 2 Q14"
setup_q14() { mkdir -p "$EXAM_DIR/KDPD00301"; rm -f "$EXAM_DIR/KDPD00301/periodic.yaml"; kdel default cronjob/hello; }
q_q14() { cat <<EOF
Developers need pods that start at a fixed time and run to completion once
each time they start.
  • create the manifest $EXAM_DIR/KDPD00301/periodic.yaml that runs the shell
    command 'date' in a single busybox container
  • it runs every minute and must complete within 22 seconds or be
    terminated by Kubernetes
  • CronJob name and container name: hello
  • create the resource and verify the job runs successfully at least once
EOF
}
v_q14() {
  local adl sdl jobs
  expect_file "$EXAM_DIR/KDPD00301/periodic.yaml" "kind: CronJob"
  expect_exists default cronjob/hello || return
  expect_eq "container name" "$(jp default cronjob/hello "{$CC.name}")" "hello"
  expect_has "image" "$(jp default cronjob/hello "{$CC.image}")" "busybox"
  expect_has "command" "$(jp default cronjob/hello "{$CC.command[*]} {$CC.args[*]}")" "date"
  case "$(jp default cronjob/hello '{.spec.schedule}')" in
    "* * * * *"|"*/1 * * * *") ok "schedule = every minute" ;;
    *) bad "schedule is '$(jp default cronjob/hello '{.spec.schedule}')', expected every minute" ;;
  esac
  adl="$(jp default cronjob/hello '{.spec.jobTemplate.spec.activeDeadlineSeconds}')"
  sdl="$(jp default cronjob/hello '{.spec.startingDeadlineSeconds}')"
  if [[ "$adl" == 22 ]]; then ok "jobTemplate.spec.activeDeadlineSeconds = 22"
  elif [[ "$sdl" == 22 ]]; then bad "startingDeadlineSeconds limits the START, not the run time: use jobTemplate.spec.activeDeadlineSeconds: 22"
  else bad "activeDeadlineSeconds: 22 not set under jobTemplate.spec"; fi
  jobs="$(kubectl get jobs -o jsonpath='{range .items[?(@.metadata.ownerReferences[0].name=="hello")]}{.status.succeeded}{" "}{end}' 2>/dev/null)"
  if [[ "$jobs" == *1* ]]; then ok "a 'hello' job has completed"; else info "no completed 'hello' job yet (runs every minute; k get jobs -w)"; fi
}
s_q14() { cat <<EOF
k create cronjob hello --image=busybox --schedule="*/1 * * * *" \$do -- date > $EXAM_DIR/KDPD00301/periodic.yaml
vi $EXAM_DIR/KDPD00301/periodic.yaml   # under spec.jobTemplate.spec add:
      activeDeadlineSeconds: 22
k apply -f $EXAM_DIR/KDPD00301/periodic.yaml
k get jobs -w        # wait for a hello-xxxxx job with COMPLETIONS 1/1
EOF
}

# --- Q15 --------------------------------------------------------------------
add q15 troubleshooting 120 nk8s "Find and fix a deployment with a bad image" \
  "k get pods -A | grep -iE 'ErrImage|ImagePull'; k get deploy -A -o wide; k set image deploy/NAME CONTAINER=IMAGE -n NS" \
  "Part 1 Q15 / Part 2 Q15"
setup_q15() {
  reset_ns app-broken; ensure_ns app-stable
  kubectl -n app-stable create deploy catalog --image=nginx:alpine >/dev/null 2>&1 || true
  kubectl -n app-broken create deploy hello-deploy --image=nginx:9.99-bad-tag --replicas=2 >/dev/null 2>&1
}
q_q15() { cat <<EOF
A deployment somewhere on the cluster is failing because an incorrect image
is specified. Locate the deployment and fix the problem
(use a valid nginx image, e.g. nginx:1.25 — the PDF's answer used nginx:1.17.4).
EOF
}
v_q15() {
  local ready want img
  expect_exists app-broken deploy/hello-deploy || return
  img="$(jp app-broken deploy/hello-deploy "{$DC.image}")"
  if [[ "$img" == *9.99-bad-tag* ]]; then bad "image is still $img"; else ok "image changed to $img"; fi
  want="$(jp app-broken deploy/hello-deploy '{.spec.replicas}')"
  ready="$(jp app-broken deploy/hello-deploy '{.status.readyReplicas}')"
  if [[ -n "$want" && "${ready:-0}" == "$want" ]]; then ok "hello-deploy ready $ready/$want"
  else bad "hello-deploy ready ${ready:-0}/${want:-?} (wait for the image pull)"; fi
}
s_q15() { cat <<'EOF'
k get pods -A | grep -iE 'errimage|imagepull'
k get deploy -n app-broken -o wide
k set image deploy/hello-deploy nginx=nginx:1.25 -n app-broken
k rollout status deploy/hello-deploy -n app-broken
EOF
}

# --- Q16 --------------------------------------------------------------------
add q16 networking 180 k8s "Label a pod to match existing NetworkPolicies" \
  "Read the policies (k get netpol -n NS -o yaml), then only label the pod; don't touch the policies" \
  "Part 1 Q16 / Part 2 Q16"
setup_q16() {
  reset_ns kdsn00201
  kubectl -n kdsn00201 run web --image=nginx:alpine -l role=web >/dev/null 2>&1
  kubectl -n kdsn00201 run storage --image=nginx:alpine -l role=storage >/dev/null 2>&1
  kubectl -n kdsn00201 run kdsn00201-newpod --image=nginx:alpine >/dev/null 2>&1
  kubectl -n kdsn00201 apply -f - >/dev/null 2>&1 <<'YAML'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-web
spec:
  podSelector:
    matchLabels: {web-access: "true"}
  policyTypes: [Ingress, Egress]
  ingress:
  - from: [{podSelector: {matchLabels: {role: web}}}]
  egress:
  - to: [{podSelector: {matchLabels: {role: web}}}]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-storage
spec:
  podSelector:
    matchLabels: {storage-access: "true"}
  policyTypes: [Ingress, Egress]
  ingress:
  - from: [{podSelector: {matchLabels: {role: storage}}}]
  egress:
  - to: [{podSelector: {matchLabels: {role: storage}}}]
YAML
}
q_q16() { cat <<EOF
You rolled out a new pod and need to allow it to communicate with the 'web'
and 'storage' pods but nothing else.

Given the running pod 'kdsn00201-newpod' (namespace kdsn00201), edit it to
use the network policies that allow it to send and receive traffic only to
and from the web and storage pods.
  • all required NetworkPolicy resources already exist
  • do NOT create, modify or delete any network policy
EOF
}
v_q16() {
  expect_exists kdsn00201 pod/kdsn00201-newpod || return
  expect_eq "label web-access"     "$(lbl kdsn00201 pod/kdsn00201-newpod web-access)" "true"
  expect_eq "label storage-access" "$(lbl kdsn00201 pod/kdsn00201-newpod storage-access)" "true"
  expect_eq "network policies untouched (count)" "$(kubectl -n kdsn00201 get netpol --no-headers 2>/dev/null | wc -l | tr -d ' ')" "3"
}
s_q16() { cat <<'EOF'
k get netpol -n kdsn00201
k describe netpol -n kdsn00201      # look at each 'PodSelector'
k label pod kdsn00201-newpod -n kdsn00201 web-access=true storage-access=true
EOF
}

# --- Q17 --------------------------------------------------------------------
add q17 troubleshooting 240 dk8s "Find a failing liveness probe, save events, fix it" \
  "k get pods -A (RESTARTS column); k get events -n NS --field-selector involvedObject.name=POD -o wide > FILE" \
  "Part 1 Q17 / Part 2 Q17"
setup_q17() {
  local n
  mkdir -p "$EXAM_DIR/KDOB00401"
  : > "$EXAM_DIR/KDOB00401/broken.txt"; : > "$EXAM_DIR/KDOB00401/error.txt"
  for n in qa test production alan; do ensure_ns "$n"; done
  kubectl -n qa create deploy qa-web --image=nginx:alpine >/dev/null 2>&1 || true
  kubectl -n test create deploy test-api --image=nginx:alpine >/dev/null 2>&1 || true
  kdel alan deploy/nginx
  kubectl -n alan apply -f - >/dev/null 2>&1 <<'YAML'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nginx
spec:
  replicas: 1
  selector:
    matchLabels: {app: nginx}
  template:
    metadata:
      labels: {app: nginx}
    spec:
      containers:
      - name: nginx
        image: nginx:alpine
        livenessProbe:
          httpGet:
            path: /does-not-exist
            port: 80
          initialDelaySeconds: 2
          periodSeconds: 3
          failureThreshold: 1
YAML
}
q_q17() { cat <<EOF
A user reports an application is unreachable due to a failing livenessProbe.
It runs in one of the namespaces qa, test, production, alan.
  • find the broken pod and write its namespace and name to
      $EXAM_DIR/KDOB00401/broken.txt   in the format <namespace>/<pod>
  • store the associated error events in
      $EXAM_DIR/KDOB00401/error.txt    (use the -o wide output specifier)
  • fix the issue (the app serves its health page on '/')
EOF
}
v_q17() {
  local pods b
  b="$(fileval "$EXAM_DIR/KDOB00401/broken.txt")"
  pods="$(kubectl -n alan get pods -o jsonpath='{.items[*].metadata.name}' 2>/dev/null)"
  if [[ "$b" == alan/nginx-* ]]; then ok "broken.txt = $b"; else bad "broken.txt: expected alan/<pod> of deployment nginx, got '${b:-<empty>}' (pods now: $pods)"; fi
  if grep -qiE 'liveness|unhealthy' "$EXAM_DIR/KDOB00401/error.txt" 2>/dev/null; then ok "error.txt contains the liveness probe events"
  else bad "error.txt does not contain the 'Unhealthy / Liveness probe failed' events"; fi
  expect_eq "fixed livenessProbe path" "$(jp alan deploy/nginx "{$DC.livenessProbe.httpGet.path}")" "/"
}
s_q17() { cat <<EOF
k get pods -A | grep -E 'qa|test|production|alan'     # look at RESTARTS
POD=\$(k get pod -n alan -o jsonpath='{.items[0].metadata.name}')
echo "alan/\$POD" > $EXAM_DIR/KDOB00401/broken.txt
k get events -n alan --field-selector involvedObject.name=\$POD -o wide > $EXAM_DIR/KDOB00401/error.txt
k edit deploy nginx -n alan          # livenessProbe.httpGet.path: /
EOF
}

# --- Q18 --------------------------------------------------------------------
add q18 storage 240 sk8s "hostPath PV, PVC with storage class 'exam', pod" \
  "Write the file on the node first (docker exec / kubectl debug node), then PV + PVC (both storageClassName: exam) + pod" \
  "Part 1 Q18 + Q20 (same task) / Part 2 Q18"
setup_q18() {
  local node
  mkdir -p "$EXAM_DIR/KDSP00101/data"
  rm -f "$EXAM_DIR/KDSP00101/data/index.html"
  kubectl delete pod -l app=my-storage-app --force --grace-period=0 --ignore-not-found >/dev/null 2>&1
  kdel default pvc/task-pv-claim
  kubectl delete pv task-pv-volume --ignore-not-found --wait=true --timeout=30s >/dev/null 2>&1
  node="$(first_worker)"; echo "$node" > "$STATE_DIR/q18_node"
}
q_q18() { local node; node="$(cat "$STATE_DIR/q18_node" 2>/dev/null)"; cat <<EOF
A project needs persistent data.
  • create a file on node ${node:-<worker>} (the exam's sk8s-node-0) at
      /opt/KDSP00101/data/index.html   with the content  Acct=Finance
  • create a PersistentVolume 'task-pv-volume' using hostPath, 1Gi, at
    /opt/KDSP00101/data on the node, access mode ReadWriteOnce,
    StorageClass name 'exam' (used to bind claims to this volume)
  • create a PersistentVolumeClaim 'task-pv-claim' requesting at least
    100Mi with access mode ReadWriteOnce
  • create a pod with label app: my-storage-app that uses the claim as a
    volume mounted at /usr/share/nginx/html

Getting onto the node (exam: ssh sk8s-node-0):
  kind on this computer: docker exec -it ${node:-<node>} sh
  anywhere (Termux too): k debug node/${node:-<node>} -it --image=$IMG_BUSYBOX
                         (the node's filesystem is under /host)
  The kind cluster from --setup-kind shares this dir on every node:
    $EXAM_DIR/KDSP00101/data
EOF
}
v_q18() {
  local pod content
  expect_exists_cluster pv/task-pv-volume || return
  expect_eq "PV capacity" "$(jpc pv/task-pv-volume '{.spec.capacity.storage}')" "1Gi"
  expect_eq "PV storageClassName" "$(jpc pv/task-pv-volume '{.spec.storageClassName}')" "exam"
  expect_eq "PV hostPath" "$(jpc pv/task-pv-volume '{.spec.hostPath.path}')" "/opt/KDSP00101/data"
  expect_has "PV accessModes" "$(jpc pv/task-pv-volume '{.spec.accessModes[*]}')" "ReadWriteOnce"
  expect_exists default pvc/task-pv-claim || return
  expect_eq "PVC bound to" "$(jp default pvc/task-pv-claim '{.spec.volumeName}')" "task-pv-volume"
  expect_eq "PVC phase" "$(jp default pvc/task-pv-claim '{.status.phase}')" "Bound"
  pod="$(kubectl get pods -l app=my-storage-app -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)"
  if [[ -z "$pod" ]]; then bad "no pod with label app=my-storage-app in namespace default"; return; fi   # ckx: a Pod with label app=my-storage-app exists in namespace default
  ok "pod $pod has label app=my-storage-app"
  expect_has "pod uses claim" "$(jp default "pod/$pod" '{.spec.volumes[*].persistentVolumeClaim.claimName}')" "task-pv-claim"
  expect_has "mountPath" "$(jp default "pod/$pod" '{.spec.containers[*].volumeMounts[*].mountPath}')" "/usr/share/nginx/html"
  content="$(kubectl exec "$pod" -- cat /usr/share/nginx/html/index.html 2>/dev/null | tr -d '\r\n')"
  if [[ "$content" == "Acct=Finance" ]]; then ok "index.html seen from the pod = Acct=Finance"
  else bad "index.html in the pod is '${content:-<missing / pod not running>}' — file must be on the node the pod runs on"; fi
}
s_q18() { local node; node="$(cat "$STATE_DIR/q18_node" 2>/dev/null)"; cat <<EOF
k debug node/${node:-<node>} -it --image=$IMG_BUSYBOX -- sh -c \\
  'mkdir -p /host/opt/KDSP00101/data && echo Acct=Finance > /host/opt/KDSP00101/data/index.html'
cat <<'YAML' | k apply -f -
apiVersion: v1
kind: PersistentVolume
metadata:
  name: task-pv-volume
spec:
  storageClassName: exam
  capacity:
    storage: 1Gi
  accessModes: [ReadWriteOnce]
  hostPath:
    path: /opt/KDSP00101/data
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: task-pv-claim
spec:
  storageClassName: exam
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 100Mi
---
apiVersion: v1
kind: Pod
metadata:
  name: task-pv-pod
  labels:
    app: my-storage-app
spec:
  # nodeName: ${node:-<node>}   # only on multi-node clusters without a shared dir
  volumes:
  - name: data
    persistentVolumeClaim:
      claimName: task-pv-claim
  containers:
  - name: nginx
    image: nginx
    volumeMounts:
    - name: data
      mountPath: /usr/share/nginx/html
YAML
# k debug leaves a node-debugger-* pod behind: k get pods; k delete pod node-debugger-...
EOF
}

# --- Q19 --------------------------------------------------------------------
add q19 multi-container 300 k8s "Adapter sidecar (fluentd) with a shared emptyDir" \
  "k apply the ConfigMap file; k create deploy ... \$do > d.yaml; add 2nd container, emptyDir at /tmp/log on both, cm at /fluentd/etc" \
  "Part 1 Q19 / Part 2 Q19"
setup_q19() {
  mkdir -p "$EXAM_DIR/KDMC00102"
  kdel default deploy/deployment-xyz cm/fluentd-config
  cat > "$EXAM_DIR/KDMC00102/fluentd-configmap.yaml" <<'YAML'
apiVersion: v1
kind: ConfigMap
metadata:
  name: fluentd-config
data:
  fluent.conf: |
    <source>
      @type tail
      path /tmp/log/input.log
      pos_file /tmp/log/input.pos
      tag log.input
      format none
    </source>
    <match log.input>
      @type file
      path /tmp/log/output
    </match>
YAML
}
q_q19() { cat <<EOF
A container writes logs in format A; another converts format A to B. Create
a deployment that runs both, so the second converts the first's logs.

Deployment 'deployment-xyz' in namespace default that:
  • has a primary container 'logger-dev', image lfccncf/busybox:1
    (busybox:1.36 accepted) running
      while true; do echo 'i luv cncf' >> /tmp/log/input.log; sleep 10; done
  • has a sidecar container 'adapter-zen', image lfccncf/fluentd:v0.12
    (fluent/fluentd:v1.16-1 accepted)
  • mounts a shared volume at /tmp/log on both containers that does NOT
    persist when the pod is deleted
  • adapter-zen reads /tmp/log/input.log and writes /tmp/log/output.* — all
    you need: create the ConfigMap from
      $EXAM_DIR/KDMC00102/fluentd-configmap.yaml
    and mount it at /fluentd/etc in adapter-zen
EOF
}
v_q19() {
  local d=deploy/deployment-xyz
  expect_exists default cm/fluentd-config || return
  expect_exists default $d || return
  expect_has "logger-dev image" "$(cjpd default $d logger-dev '.image')" "busybox"
  expect_has "logger-dev command" "$(cjpd default $d logger-dev '.command[*]') $(cjpd default $d logger-dev '.args[*]')" "/tmp/log/input.log"
  expect_has "adapter-zen image" "$(cjpd default $d adapter-zen '.image')" "fluentd"
  expect_has "logger-dev mounts /tmp/log"   "$(cjpd default $d logger-dev '.volumeMounts[*].mountPath')" "/tmp/log"
  expect_has "adapter-zen mounts /tmp/log"  "$(cjpd default $d adapter-zen '.volumeMounts[*].mountPath')" "/tmp/log"
  expect_has "adapter-zen mounts /fluentd/etc" "$(cjpd default $d adapter-zen '.volumeMounts[*].mountPath')" "/fluentd/etc"
  expect_set "emptyDir volume" "$(jp default $d '{.spec.template.spec.volumes[*].emptyDir}')"
  expect_has "configMap volume" "$(jp default $d '{.spec.template.spec.volumes[*].configMap.name}')" "fluentd-config"
}
s_q19() { cat <<EOF
k apply -f $EXAM_DIR/KDMC00102/fluentd-configmap.yaml
k create deploy deployment-xyz --image=lfccncf/busybox:1 \$do > xyz.yaml
vi xyz.yaml   # pod template spec:
      volumes:
      - name: logs
        emptyDir: {}
      - name: cfg
        configMap:
          name: fluentd-config
      containers:
      - name: logger-dev
        image: lfccncf/busybox:1
        command: ["sh", "-c", "while true; do echo 'i luv cncf' >> /tmp/log/input.log; sleep 10; done"]
        volumeMounts:
        - {name: logs, mountPath: /tmp/log}
      - name: adapter-zen
        image: lfccncf/fluentd:v0.12
        volumeMounts:
        - {name: logs, mountPath: /tmp/log}
        - {name: cfg, mountPath: /fluentd/etc}
k apply -f xyz.yaml
EOF
}

# --- Q20 --------------------------------------------------------------------
add q20 probes 120 k8s "Readiness probe in a deployment manifest" \
  "Edit the manifest file, add readinessProbe under the container, k apply -f it" \
  "Part 2 Q20 (PDF text truncated — details reconstructed)"
setup_q20() {
  reset_ns staging
  mkdir -p "$EXAM_HOME/spicy-pikachu"
  cat > "$EXAM_HOME/spicy-pikachu/backend-deployment.yaml" <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: backend-deployment
  namespace: staging
spec:
  replicas: 2
  selector:
    matchLabels: {app: backend}
  template:
    metadata:
      labels: {app: backend}
    spec:
      containers:
      - name: backend
        image: $IMG_BUSYBOX
        command: ["sh", "-c", "mkdir -p /www && echo ok > /www/healthz && exec httpd -f -p 8081 -h /www"]
        ports:
        - containerPort: 8081
YAML
  kubectl apply -f "$EXAM_HOME/spicy-pikachu/backend-deployment.yaml" >/dev/null 2>&1
}
q_q20() { cat <<EOF
Deployment 'backend-deployment' in namespace 'staging' runs a web app on
port 8081. Modify its manifest file
    ~/spicy-pikachu/backend-deployment.yaml
    (= $EXAM_HOME/spicy-pikachu/backend-deployment.yaml)
adding a readiness probe that checks the endpoint /healthz on port 8081,
with initialDelaySeconds 8 and periodSeconds 5. Apply the changed file.
(The PDF only kept the first sentence of this task; the rest is the usual
 wording of this exam question.)
EOF
}
v_q20() {
  local d=deploy/backend-deployment
  expect_exists staging $d || return
  expect_eq "readinessProbe path" "$(jp staging $d "{$DC.readinessProbe.httpGet.path}")" "/healthz"
  expect_eq "readinessProbe port" "$(jp staging $d "{$DC.readinessProbe.httpGet.port}")" "8081"
  expect_eq "initialDelaySeconds" "$(jp staging $d "{$DC.readinessProbe.initialDelaySeconds}")" "8"
  expect_eq "periodSeconds"       "$(jp staging $d "{$DC.readinessProbe.periodSeconds}")" "5"
  expect_file "$EXAM_HOME/spicy-pikachu/backend-deployment.yaml" "readinessProbe"
}
s_q20() { cat <<EOF
vi $EXAM_HOME/spicy-pikachu/backend-deployment.yaml   # under the container:
        readinessProbe:
          httpGet:
            path: /healthz
            port: 8081
          initialDelaySeconds: 8
          periodSeconds: 5
k apply -f $EXAM_HOME/spicy-pikachu/backend-deployment.yaml
EOF
}

# --- Q21 --------------------------------------------------------------------
add q21 rbac 45 k8s "Use an existing ServiceAccount in a deployment" \
  "k set sa deploy app-1 app -n frontend" "Part 2 Q21"
setup_q21() {
  ensure_ns frontend
  kubectl -n frontend create sa app >/dev/null 2>&1 || true
  kdel frontend deploy/app-1
  kubectl -n frontend create deploy app-1 --image=nginx:alpine >/dev/null 2>&1
}
q_q21() { echo "Update deployment 'app-1' in namespace 'frontend' to use the existing ServiceAccount 'app'."; }
v_q21() {
  expect_exists frontend deploy/app-1 || return
  expect_eq "serviceAccountName" "$(jp frontend deploy/app-1 '{.spec.template.spec.serviceAccountName}')" "app"
}
s_q21() { echo "k set sa deploy app-1 app -n frontend"; }

# --- Q22 --------------------------------------------------------------------
add q22 rbac 180 k8s "Fix an RBAC error by choosing the right ServiceAccount" \
  "k logs deploy/NAME -n gorilla; k get rolebinding -n gorilla -o wide (ROLE + SERVICEACCOUNTS); k describe role" \
  "Part 2 Q22"
setup_q22() {
  reset_ns gorilla
  mkdir -p "$EXAM_HOME/prompt/escargot"
  kubectl -n gorilla create sa monkey   >/dev/null 2>&1
  kubectl -n gorilla create sa banana   >/dev/null 2>&1
  kubectl -n gorilla create sa kangaroo >/dev/null 2>&1
  kubectl -n gorilla create role pod-viewer    --verb=get,list,watch --resource=pods        >/dev/null 2>&1
  kubectl -n gorilla create role deploy-viewer --verb=get,list,watch --resource=deployments >/dev/null 2>&1
  kubectl -n gorilla create role secret-reader --verb=get              --resource=secrets   >/dev/null 2>&1
  kubectl -n gorilla create rolebinding monkey-binding   --role=pod-viewer    --serviceaccount=gorilla:monkey   >/dev/null 2>&1
  kubectl -n gorilla create rolebinding banana-binding   --role=secret-reader --serviceaccount=gorilla:banana   >/dev/null 2>&1
  kubectl -n gorilla create rolebinding kangaroo-binding --role=deploy-viewer --serviceaccount=gorilla:kangaroo >/dev/null 2>&1
  cat > "$EXAM_HOME/prompt/escargot/buffalo-deployment.yaml" <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: buffalo-deployment
  namespace: gorilla
spec:
  replicas: 1
  selector:
    matchLabels: {app: buffalo}
  template:
    metadata:
      labels: {app: buffalo}
    spec:
      containers:
      - name: buffalo
        image: $IMG_KUBECTL
        command: ["kubectl", "get", "deployments", "-n", "gorilla", "--watch"]
YAML
  kubectl apply -f "$EXAM_HOME/prompt/escargot/buffalo-deployment.yaml" >/dev/null 2>&1
}
q_q22() { cat <<EOF
A pod of deployment 'buffalo-deployment' in namespace 'gorilla' is logging
errors.
  1. look at the logs and identify the error messages, including
     User "system:serviceaccount:gorilla:default" cannot list resource
     "deployments" ... in the namespace "gorilla"
  2. update buffalo-deployment to resolve the errors. Its manifest is at
     ~/prompt/escargot/buffalo-deployment.yaml
     (= $EXAM_HOME/prompt/escargot/buffalo-deployment.yaml)
     Use one of the existing ServiceAccounts — don't create RBAC objects.
EOF
}
v_q22() {
  local sa
  expect_exists gorilla deploy/buffalo-deployment || return
  sa="$(jp gorilla deploy/buffalo-deployment '{.spec.template.spec.serviceAccountName}')"
  expect_eq "serviceAccountName" "$sa" "kangaroo"
  expect_eq "can-i list deployments as ${sa:-default}" \
    "$(kubectl auth can-i list deployments -n gorilla --as="system:serviceaccount:gorilla:${sa:-default}" 2>/dev/null)" "yes"
  expect_file "$EXAM_HOME/prompt/escargot/buffalo-deployment.yaml" "serviceAccountName: kangaroo"
}
s_q22() { cat <<EOF
k logs deploy/buffalo-deployment -n gorilla
k get rolebinding -n gorilla -o wide          # ROLE and SERVICEACCOUNTS columns
k describe role deploy-viewer -n gorilla      # -> deployments: get list watch
vi $EXAM_HOME/prompt/escargot/buffalo-deployment.yaml
#   spec.template.spec.serviceAccountName: kangaroo
k apply -f $EXAM_HOME/prompt/escargot/buffalo-deployment.yaml
EOF
}

# --- Q23 --------------------------------------------------------------------
add q23 services 150 k8s "Scale, add pod label role=userUI, NodePort on 8888" \
  "k edit deploy (replicas + template label); k expose deploy --name=cherry --type=NodePort --port=8888" \
  "Part 2 Q23"
setup_q23() {
  reset_ns ckad00017
  kubectl -n ckad00017 create deploy ckad00017-deployment --image=nginx:alpine --replicas=1 --port=80 >/dev/null 2>&1
}
q_q23() { cat <<EOF
  1. update deployment 'ckad00017-deployment' in namespace ckad00017 to
     • run 2 replicas
     • add the label role=userUI to its pods
  2. create a NodePort service 'cherry' in namespace ckad00017 exposing the
     deployment on TCP port 8888
EOF
}
v_q23() {
  expect_exists ckad00017 deploy/ckad00017-deployment || return
  expect_eq "replicas" "$(jp ckad00017 deploy/ckad00017-deployment '{.spec.replicas}')" "2"
  expect_eq "template label role" "$(tlbl ckad00017 deploy/ckad00017-deployment role)" "userUI"
  expect_exists ckad00017 svc/cherry || return
  expect_eq "service type" "$(jp ckad00017 svc/cherry '{.spec.type}')" "NodePort"
  expect_eq "service port" "$(jp ckad00017 svc/cherry '{.spec.ports[0].port}')" "8888"
  expect_svc_selects ckad00017 cherry ckad00017-deployment
}
s_q23() { cat <<'EOF'
k edit deploy ckad00017-deployment -n ckad00017
#   spec.replicas: 2 ; spec.template.metadata.labels: add  role: userUI
k expose deploy ckad00017-deployment -n ckad00017 --name=cherry --type=NodePort --port=8888 --target-port=80
EOF
}

# --- Q24 --------------------------------------------------------------------
add q24 pods 120 k8s "Pod with requests 300m CPU / 1Gi" \
  'k run ... -n pod-resources $do > p.yaml; add resources.requests' "Part 2 Q24"
setup_q24() { ensure_ns pod-resources; kdel pod-resources pod/nginx-resources; }
q_q24() { cat <<EOF
Create a pod 'nginx-resources' in the existing namespace 'pod-resources':
  • single container, image nginx:stable
  • resource requests: 300m CPU and 1Gi memory
EOF
}
v_q24() {
  expect_exists pod-resources pod/nginx-resources || return
  expect_eq "image" "$(jp pod-resources pod/nginx-resources "{$PC.image}")" "nginx:stable"
  expect_eq "requests.cpu"    "$(jp pod-resources pod/nginx-resources "{$PC.resources.requests.cpu}")" "300m"
  expect_eq "requests.memory" "$(jp pod-resources pod/nginx-resources "{$PC.resources.requests.memory}")" "1Gi"
}
s_q24() { cat <<'EOF'
k run nginx-resources --image=nginx:stable -n pod-resources $do > nr.yaml
vi nr.yaml     # resources: {requests: {cpu: 300m, memory: 1Gi}}
k apply -f nr.yaml
EOF
}

# --- Q25 --------------------------------------------------------------------
add q25 deployments 120 k8s "Deployment 'expose': 6 replicas, NGINX_PORT=8001" \
  'k create deploy expose ... --replicas=6 --port=8001 -n ckad00014; k set env deploy/expose NGINX_PORT=8001 -n ckad00014' \
  "Part 2 Q25"
setup_q25() { ensure_ns ckad00014; kdel ckad00014 deploy/expose; }
q_q25() { cat <<EOF
Create deployment 'expose' in the existing namespace ckad00014:
  • 6 replicas, single container, image lfccncf/nginx:1.13.7 (nginx:1.13.7 accepted)
  • env variable NGINX_PORT=8001, and expose port 8001
EOF
}
v_q25() {
  expect_exists ckad00014 deploy/expose || return
  expect_eq "replicas" "$(jp ckad00014 deploy/expose '{.spec.replicas}')" "6"
  expect_has "image" "$(jp ckad00014 deploy/expose "{$DC.image}")" "nginx:1.13.7"
  expect_eq "env NGINX_PORT" "$(jp ckad00014 deploy/expose "{$DC.env[?(@.name==\"NGINX_PORT\")].value}")" "8001"
  expect_eq "containerPort" "$(jp ckad00014 deploy/expose "{$DC.ports[0].containerPort}")" "8001"
}
s_q25() { cat <<'EOF'
k create deploy expose --image=lfccncf/nginx:1.13.7 --replicas=6 --port=8001 -n ckad00014
k set env deploy/expose NGINX_PORT=8001 -n ckad00014
EOF
}

# --- Q26 --------------------------------------------------------------------
add q26 deployments 150 k8s "Fix a deprecated apiVersion and deploy" \
  "extensions/v1beta1 Deployment -> apps/v1, which also requires spec.selector.matchLabels" \
  "Part 2 Q26"
setup_q26() {
  reset_ns cobra
  mkdir -p "$EXAM_HOME/credible-mite"
  cat > "$EXAM_HOME/credible-mite/www.yaml" <<'YAML'
apiVersion: extensions/v1beta1
kind: Deployment
metadata:
  name: www
spec:
  replicas: 2
  template:
    metadata:
      labels:
        app: www
    spec:
      containers:
      - name: www
        image: nginx:alpine
        ports:
        - containerPort: 80
YAML
}
q_q26() { cat <<EOF
  1. fix any API deprecation issues in the manifest
       ~/credible-mite/www.yaml   (= $EXAM_HOME/credible-mite/www.yaml)
     so the application can be deployed on this cluster
  2. deploy the application from the updated file in namespace 'cobra'
EOF
}
v_q26() {
  expect_exists cobra deploy/www || return
  expect_eq "replicas" "$(jp cobra deploy/www '{.spec.replicas}')" "2"
  expect_eq "selector app" "$(jp cobra deploy/www '{.spec.selector.matchLabels.app}')" "www"
  expect_file "$EXAM_HOME/credible-mite/www.yaml" "apiVersion: apps/v1"
}
s_q26() { cat <<EOF
vi $EXAM_HOME/credible-mite/www.yaml
#   apiVersion: apps/v1
#   spec:
#     selector:
#       matchLabels:
#         app: www
k apply -f $EXAM_HOME/credible-mite/www.yaml -n cobra
# k api-resources | grep -i deploy   shows the served API group/version
EOF
}

# --- Q27 --------------------------------------------------------------------
add q27 config 120 k8s "Secret app-secret consumed as env BEST_VARIABLE" \
  "k create secret generic app-secret --from-literal=key3=value1; pod yaml with secretKeyRef" \
  "Part 2 Q27"
setup_q27() { kdel default pod/nginx-secret secret/app-secret; }
q_q27() { cat <<EOF
  1. create secret 'app-secret' in namespace default with key3=value1
  2. create pod 'nginx-secret' in namespace default, single container,
     image nginx:stable
  3. add env variable BEST_VARIABLE consuming the value of secret key key3
EOF
}
v_q27() {
  expect_exists default secret/app-secret || return
  expect_eq "secret key3" "$(jp default secret/app-secret '{.data.key3}' | base64 -d 2>/dev/null)" "value1"
  expect_exists default pod/nginx-secret || return
  expect_eq "image" "$(jp default pod/nginx-secret "{$PC.image}")" "nginx:stable"
  expect_eq "BEST_VARIABLE secretKeyRef.name" "$(jp default pod/nginx-secret "{$PC.env[?(@.name==\"BEST_VARIABLE\")].valueFrom.secretKeyRef.name}")" "app-secret"
  expect_eq "BEST_VARIABLE secretKeyRef.key"  "$(jp default pod/nginx-secret "{$PC.env[?(@.name==\"BEST_VARIABLE\")].valueFrom.secretKeyRef.key}")" "key3"
}
s_q27() { cat <<'EOF'
k create secret generic app-secret --from-literal=key3=value1
k run nginx-secret --image=nginx:stable $do > ns.yaml
vi ns.yaml
    env:
    - name: BEST_VARIABLE
      valueFrom:
        secretKeyRef: {name: app-secret, key: key3}
k apply -f ns.yaml
EOF
}

# --- Q28 --------------------------------------------------------------------
add q28 deployments 180 k8s "Rolling update settings, new image, rollback (web1)" \
  "k patch/edit strategy.rollingUpdate; k set image; k rollout undo" "Part 2 Q28"
setup_q28() {
  reset_ns ckad00015
  kubectl -n ckad00015 create deploy web1 --image=nginx:1.12 --replicas=3 >/dev/null 2>&1
  kubectl -n ckad00015 rollout status deploy/web1 --timeout=60s >/dev/null 2>&1 || true
}
q_q28() { cat <<EOF
  1. update the rolling update settings of deployment 'web1' in namespace
     ckad00015: maxSurge 2 and maxUnavailable 5%
     (the PDF text reads "59", most likely a garbled "5%")
  2. update web1 to image tag 1.13.7 for lfccncf/nginx (here nginx:1.13.7)
  3. roll web1 back to its previous version
EOF
}
v_q28() {
  local ms rev
  expect_exists ckad00015 deploy/web1 || return
  ms="$(jp ckad00015 deploy/web1 '{.spec.strategy.rollingUpdate.maxSurge}')"
  if [[ "$ms" == 2 || "$ms" == 2% ]]; then ok "maxSurge = $ms"; else bad "maxSurge: expected 2, got '${ms:-<empty>}'"; fi
  expect_eq "maxUnavailable" "$(jp ckad00015 deploy/web1 '{.spec.strategy.rollingUpdate.maxUnavailable}')" "5%"
  expect_has "image after rollback" "$(jp ckad00015 deploy/web1 "{$DC.image}")" "1.12"
  rev="$(jp ckad00015 deploy/web1 '{.metadata.annotations.deployment\.kubernetes\.io/revision}')"
  if [[ "$rev" =~ ^[0-9]+$ ]] && (( rev >= 3 )); then ok "revision $rev (update + rollback happened)"
  else bad "revision is '${rev:-?}', expected >= 3 after update and rollback"; fi
}
s_q28() { cat <<'EOF'
k patch deploy web1 -n ckad00015 -p '{"spec":{"strategy":{"rollingUpdate":{"maxSurge":2,"maxUnavailable":"5%"}}}}'
k set image deploy/web1 nginx=nginx:1.13.7 -n ckad00015
k rollout status deploy/web1 -n ckad00015
k rollout undo deploy/web1 -n ckad00015
EOF
}

# --- Q29 --------------------------------------------------------------------
add q29 security 150 k8s "securityContext: runAsUser 30000, no privilege escalation" \
  "Edit the manifest: runAsUser (pod or container level) + container securityContext.allowPrivilegeEscalation: false" \
  "Part 2 Q29"
setup_q29() {
  reset_ns quetzal
  cat > "$EXAM_HOME/broker-deployment.yaml" <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: broker-deployment
  namespace: quetzal
spec:
  replicas: 1
  selector:
    matchLabels: {app: broker}
  template:
    metadata:
      labels: {app: broker}
    spec:
      containers:
      - name: broker
        image: $IMG_BUSYBOX
        command: ["sleep", "3600"]
YAML
  kubectl apply -f "$EXAM_HOME/broker-deployment.yaml" >/dev/null 2>&1
}
q_q29() { cat <<EOF
Modify deployment 'broker-deployment' in namespace 'quetzal' so its containers
  1. run with user ID 30000
  2. are forbidden from privilege escalation
Its manifest: ~/broker-deployment.yaml (= $EXAM_HOME/broker-deployment.yaml)
EOF
}
v_q29() {
  local pu cu
  expect_exists quetzal deploy/broker-deployment || return
  pu="$(jp quetzal deploy/broker-deployment '{.spec.template.spec.securityContext.runAsUser}')"
  cu="$(jp quetzal deploy/broker-deployment "{$DC.securityContext.runAsUser}")"
  if [[ "$pu" == 30000 || "$cu" == 30000 ]]; then ok "runAsUser = 30000"; else bad "runAsUser: expected 30000 (pod or container level)"; fi
  expect_eq "allowPrivilegeEscalation" "$(jp quetzal deploy/broker-deployment "{$DC.securityContext.allowPrivilegeEscalation}")" "false"
}
s_q29() { cat <<EOF
vi $EXAM_HOME/broker-deployment.yaml    # under the container:
        securityContext:
          runAsUser: 30000
          allowPrivilegeEscalation: false
k apply -f $EXAM_HOME/broker-deployment.yaml
EOF
}

# --- Q30 --------------------------------------------------------------------
add q30 networking 150 k8s "Label a pod for an existing web+db NetworkPolicy" \
  "k get netpol -n ckad00018 -o yaml: match the policy's podSelector with a pod label" "Part 2 Q30"
setup_q30() {
  reset_ns ckad00018
  kubectl -n ckad00018 run web --image=nginx:alpine -l app=web >/dev/null 2>&1
  kubectl -n ckad00018 run db  --image=nginx:alpine -l app=db  >/dev/null 2>&1
  kubectl -n ckad00018 run ckad00018-newpod --image=nginx:alpine >/dev/null 2>&1
  kubectl -n ckad00018 apply -f - >/dev/null 2>&1 <<'YAML'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-web-db
spec:
  podSelector:
    matchLabels: {access: web-db}
  policyTypes: [Ingress, Egress]
  ingress:
  - from:
    - podSelector: {matchLabels: {app: web}}
    - podSelector: {matchLabels: {app: db}}
  egress:
  - to:
    - podSelector: {matchLabels: {app: web}}
    - podSelector: {matchLabels: {app: db}}
YAML
}
q_q30() { cat <<EOF
Update pod 'ckad00018-newpod' in namespace ckad00018 to use a NetworkPolicy
that allows the pod to send and receive traffic only to and from the pods
'web' and 'db'. Don't create, modify or delete network policies.
EOF
}
v_q30() {
  expect_exists ckad00018 pod/ckad00018-newpod || return
  expect_eq "label access" "$(lbl ckad00018 pod/ckad00018-newpod access)" "web-db"
  expect_eq "network policies untouched (count)" "$(kubectl -n ckad00018 get netpol --no-headers 2>/dev/null | wc -l | tr -d ' ')" "2"
}
s_q30() { cat <<'EOF'
k get netpol -n ckad00018 -o yaml
k label pod ckad00018-newpod -n ckad00018 access=web-db
EOF
}

# --- Q31 --------------------------------------------------------------------
add q31 deployments 240 k8s "Canary deployment: 40% of traffic, max 10 pods" \
  "Copy the deployment (k get -o yaml), rename, keep the pod labels the service selects; 6 current + 4 canary" \
  "Part 2 Q31"
setup_q31() {
  reset_ns goshawk
  kubectl -n goshawk create deploy current-krill-deployment --image=nginx:alpine --replicas=5 >/dev/null 2>&1
  kubectl -n goshawk expose deploy current-krill-deployment --name=krill-service --port=80 >/dev/null 2>&1
}
q_q31() { cat <<EOF
You are preparing a canary deployment for a new release.
Service 'krill-service' in namespace goshawk points to 5 pods created by
deployment 'current-krill-deployment'.
  1. create an identical deployment 'canary-krill-deployment' in the same
     namespace
  2. adjust the deployments so that
     • at most 10 pods run in namespace goshawk
     • 40% of krill-service's traffic goes to the canary pods
EOF
}
v_q31() {
  local cur can total sel
  expect_exists goshawk deploy/current-krill-deployment || return
  expect_exists goshawk deploy/canary-krill-deployment || return
  cur="$(jp goshawk deploy/current-krill-deployment '{.spec.replicas}')"; cur=${cur:-0}
  can="$(jp goshawk deploy/canary-krill-deployment '{.spec.replicas}')"; can=${can:-0}
  total=$(( cur + can ))
  if (( total > 0 && total <= 10 )); then ok "total replicas $total (<= 10)"; else bad "total replicas $total (must be 1..10)"; fi
  if (( total > 0 && can * 100 == total * 40 )); then ok "canary share 40% ($can of $total)"
  else bad "canary share is $can of $total, needs to be 40% (6+4 or 3+2)"; fi
  sel="$(jp goshawk svc/krill-service '{.spec.selector.app}')"
  expect_eq "canary pods carry the service label app" "$(tlbl goshawk deploy/canary-krill-deployment app)" "$sel"   # ckx: canary Pods carry the label the Service selects
}
s_q31() { cat <<'EOF'
k get deploy current-krill-deployment -n goshawk -o yaml > canary.yaml
vi canary.yaml    # metadata.name: canary-krill-deployment, replicas: 4,
                  # delete status, uid, resourceVersion, creationTimestamp
k apply -f canary.yaml
k scale deploy current-krill-deployment -n goshawk --replicas=6
EOF
}

# --- Q32 --------------------------------------------------------------------
add q32 config 180 k8s "Memory request/limit within a LimitRange" \
  "k describe limitrange -n crayfish (Max memory); k set resources deploy nosql --requests=memory=160Mi --limits=memory=<max/2>" \
  "Part 2 Q32"
setup_q32() {
  reset_ns crayfish
  kubectl -n crayfish apply -f - >/dev/null 2>&1 <<'YAML'
apiVersion: v1
kind: LimitRange
metadata:
  name: mem-limit-range
spec:
  limits:
  - type: Container
    max:
      memory: 1Gi
    min:
      memory: 64Mi
YAML
  kubectl -n crayfish apply -f - >/dev/null 2>&1 <<'YAML'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nosql
spec:
  replicas: 1
  selector:
    matchLabels: {app: nosql}
  template:
    metadata:
      labels: {app: nosql}
    spec:
      containers:
      - name: nosql
        image: redis:alpine
        resources:
          requests:
            memory: 2Gi
          limits:
            memory: 2Gi
YAML
}
q_q32() { cat <<EOF
The pod of deployment 'nosql' in namespace 'crayfish' fails to start because
its container runs out of resources. Update the deployment so the container
  1. requests 160M of memory   (160Mi accepted)
  2. limits memory to half the maximum memory constraint set for the
     crayfish namespace
EOF
}
v_q32() {
  local req lim
  expect_exists crayfish deploy/nosql || return
  req="$(jp crayfish deploy/nosql "{$DC.resources.requests.memory}")"
  lim="$(jp crayfish deploy/nosql "{$DC.resources.limits.memory}")"
  if [[ "$req" == 160Mi || "$req" == 160M ]]; then ok "requests.memory = $req"; else bad "requests.memory: expected 160M/160Mi, got '${req:-<empty>}'"; fi
  if [[ "$lim" == 512Mi ]]; then ok "limits.memory = 512Mi (half of 1Gi)"; else bad "limits.memory: expected 512Mi (half of the 1Gi max), got '${lim:-<empty>}'"; fi
}
s_q32() { cat <<'EOF'
k describe limitrange -n crayfish          # Max memory 1Gi -> half = 512Mi
k set resources deploy nosql -n crayfish --requests=memory=160Mi --limits=memory=512Mi
k get pods -n crayfish
EOF
}

# --- Q33 --------------------------------------------------------------------
add q33 containers 180 k8s "Build an image and export it as an OCI archive" \
  "podman build -t macque:3.0 DIR; podman save --format oci-archive -o FILE macque:3.0 (docker: docker save -o FILE)" \
  "Part 2 Q33"
setup_q33() {
  mkdir -p "$EXAM_HOME/human-stork/build"
  rm -f "$EXAM_HOME/human-stork/macque-3.0.tar"
  cat > "$EXAM_HOME/human-stork/build/Dockerfile" <<'DOCKER'
FROM alpine:3.19
CMD ["echo", "hello from macque 3.0"]
DOCKER
}
q_q33() {
  local tool="none found"
  command -v podman >/dev/null 2>&1 && tool="podman"
  [[ "$tool" == "none found" ]] && command -v docker >/dev/null 2>&1 && tool="docker"
  cat <<EOF
A Dockerfile is prepared at ~/human-stork/build/Dockerfile
(= $EXAM_HOME/human-stork/build/Dockerfile)
  1. build a container image named 'macque' with tag 3.0 using any tool
  2. export the built image in OCI format to
       ~/human-stork/macque-3.0.tar  (= $EXAM_HOME/human-stork/macque-3.0.tar)
Container tool on this machine: $tool
(Termux has no docker/podman — do this task on your computer and copy the
 tar to the path above, or skip it.)
EOF
}
v_q33() {
  local f="$EXAM_HOME/human-stork/macque-3.0.tar" list meta
  [[ -s "$f" ]] || { bad "$f not found or empty"; return; }   # ckx: the image archive exists
  ok "archive exists"
  if ! list="$(tar -tf "$f" 2>/dev/null)"; then bad "not a valid tar archive"; return; fi   # ckx: the file is a valid tar archive
  if grep -qx 'index.json' <<< "$list"; then ok "OCI layout (index.json)"
  elif grep -qx 'manifest.json' <<< "$list"; then ok "docker-archive (manifest.json) — 'podman save --format oci-archive' gives a pure OCI layout"
  else bad "archive has neither index.json nor manifest.json"; return; fi
  meta="$(tar -xOf "$f" index.json manifest.json 2>/dev/null)"
  if [[ "$meta" == *macque* || "$meta" == *'"3.0"'* || "$meta" == *':3.0'* ]]; then ok "image reference macque:3.0 found"
  else bad "image name/tag macque:3.0 not found in the archive metadata"; fi
}
s_q33() { cat <<EOF
cd $EXAM_HOME/human-stork/build
podman build -t macque:3.0 .
podman save --format oci-archive -o $EXAM_HOME/human-stork/macque-3.0.tar macque:3.0
# docker:
docker build -t macque:3.0 . && docker save -o $EXAM_HOME/human-stork/macque-3.0.tar macque:3.0
EOF
}

###############################################################################
#        DRILLS d01-d15  (PDF Part 1 Q21-Q96: the short command questions)
#  The PDF asks these as multiple choice. The real exam is hands-on, so they
#  are turned into small tasks whose results the trainer can check.
#  Answers go into files under $DRILL_DIR/<id>/.
###############################################################################
dd() { printf '%s/%s' "$DRILL_DIR" "$1"; }
drill_dir_reset() { rm -rf "$(dd "$1")"; mkdir -p "$(dd "$1")"; }

# --- d01 listing & querying -------------------------------------------------
add d01 query 240 k8s "Listing and querying (get, -A, --sort-by, jsonpath)" \
  "k get ns; k get po -A; k get po --sort-by=.metadata.name; -o jsonpath='{.items[*].metadata.name}'" \
  "Part 1 Q21 Q22 Q23 Q46 Q55 Q59 Q60 Q90 Q91"
setup_d01() {
  local p
  drill_dir_reset d01; reset_ns drill-list
  for p in charlie alpha bravo; do kubectl -n drill-list run "$p" --image="$IMG_BUSYBOX" -- sleep 86400 >/dev/null 2>&1; done
  kubectl -n drill-list create svc clusterip lister --tcp=80:80 >/dev/null 2>&1
  kubectl -n drill-list create secret generic drill-token --from-literal=t=1 >/dev/null 2>&1
}
q_d01() { local D; D="$(dd d01)"; cat <<EOF
Write the output of each command to the given file:
  1. all namespaces                                   -> $D/namespaces.txt
  2. all pods in all namespaces                       -> $D/all-pods.txt
  3. pods of namespace drill-list, sorted by name     -> $D/sorted.txt
  4. ONLY the name and namespace of every pod in
     drill-list, using a jsonpath expression          -> $D/jsonpath.txt
  5. services of namespace drill-list                 -> $D/services.txt
  6. secrets in all namespaces                        -> $D/secrets.txt
  7. service accounts in all namespaces               -> $D/sa.txt
EOF
}
v_d01() {
  local D a b c; D="$(dd d01)"
  expect_file "$D/namespaces.txt" "drill-list" && expect_file "$D/namespaces.txt" "kube-system"
  expect_file "$D/all-pods.txt" "kube-system" && expect_file "$D/all-pods.txt" "alpha"
  if expect_file "$D/sorted.txt" "charlie"; then
    a="$(grep -n alpha "$D/sorted.txt" | head -1 | cut -d: -f1)"; b="$(grep -n bravo "$D/sorted.txt" | head -1 | cut -d: -f1)"; c="$(grep -n charlie "$D/sorted.txt" | head -1 | cut -d: -f1)"
    if [[ -n "$a" && -n "$b" && -n "$c" ]] && (( a < b && b < c )); then ok "sorted.txt is in name order"; else bad "sorted.txt is not sorted by name"; fi
  fi
  if expect_file "$D/jsonpath.txt" "drill-list"; then
    if grep -q 'NAME' "$D/jsonpath.txt"; then bad "jsonpath.txt has a table header — use -o jsonpath"
    elif grep -q alpha "$D/jsonpath.txt" && grep -q charlie "$D/jsonpath.txt"; then ok "jsonpath.txt has pod names and namespace"
    else bad "jsonpath.txt misses pod names"; fi
  fi
  expect_file "$D/services.txt" "lister"
  expect_file "$D/secrets.txt" "drill-token" && expect_file "$D/secrets.txt" "NAMESPACE"   # header proves -A
  expect_file "$D/sa.txt" "kube-system"
}
s_d01() { local D; D="$(dd d01)"; cat <<EOF
k get ns > $D/namespaces.txt                          # Q21
k get po -A > $D/all-pods.txt                         # Q22 (PDF: --all-namespaces)
k get po -n drill-list --sort-by=.metadata.name > $D/sorted.txt          # Q55
k get po -n drill-list -o jsonpath="{.items[*]['metadata.name', 'metadata.namespace']}" > $D/jsonpath.txt   # Q60
k get svc -n drill-list > $D/services.txt             # Q59
k get secret -A > $D/secrets.txt                      # Q90
k get sa -A > $D/sa.txt                               # Q46 (Q91: k get sa = default ns)
# nicer jsonpath: '{range .items[*]}{.metadata.name}{"\t"}{.metadata.namespace}{"\n"}{end}'
EOF
}

# --- d02 multi-container: logs and exec -------------------------------------
add d02 observability 240 k8s "Multi-container pod: logs -c, logs -p, exec -c" \
  "k run busybox --image=busybox \$do -- ... > p.yaml, duplicate the container 3x; k logs POD -c C; k exec POD -c C -- ls" \
  "Part 1 Q24 Q25 Q26 Q63 Q82"
setup_d02() { drill_dir_reset d02; reset_ns drill-multi; }
q_d02() { local D; D="$(dd d02)"; cat <<EOF
Namespace drill-multi:
  1. create pod 'busybox' with three containers, image $IMG_BUSYBOX:
       busybox1: echo hello from busybox1; sleep 3600
       busybox2: echo hello from busybox2; sleep 3600
       busybox3: echo hello from busybox3; sleep 3600
  2. save the logs of container busybox2   -> $D/busybox2.log
  3. run 'ls /' in container busybox3      -> $D/ls.txt
  4. (no file) how would you see the logs of the previous instance of
     busybox2 if it had crashed?
EOF
}
v_d02() {
  local D; D="$(dd d02)"
  expect_exists drill-multi pod/busybox || return
  expect_eq "containers" "$(jp drill-multi pod/busybox '{.spec.containers[*].name}')" "busybox1 busybox2 busybox3"
  expect_has "busybox3 command" "$(cjp drill-multi pod/busybox busybox3 '.command[*]') $(cjp drill-multi pod/busybox busybox3 '.args[*]')" "hello from busybox3"
  expect_file "$D/busybox2.log" "hello from busybox2"
  expect_file_not "$D/busybox2.log" "hello from busybox1"
  expect_file "$D/ls.txt" "etc"
}
s_d02() { local D; D="$(dd d02)"; cat <<EOF
k run busybox --image=$IMG_BUSYBOX -n drill-multi \$do -- sh -c 'echo hello from busybox1; sleep 3600' > mc.yaml
vi mc.yaml     # rename container to busybox1, copy it twice as busybox2 / busybox3
k apply -f mc.yaml
k logs busybox -c busybox2 -n drill-multi > $D/busybox2.log             # Q24
k exec busybox -c busybox3 -n drill-multi -- ls / > $D/ls.txt            # Q26
k logs busybox -c busybox2 -n drill-multi --previous     # Q25 / Q63 (-p)
EOF
}

# --- d03 labels and selectors -----------------------------------------------
add d03 labels 240 k8s "Labels: create, add, overwrite, select" \
  "k run ... -l env=dev; k label pod P1 P2 app=nginx; --overwrite; k get po -l 'env in (dev,prod)'; -L env; --show-labels" \
  "Part 1 Q27 Q28 Q29 Q30 Q64 Q65 Q83 Q84"
setup_d03() { drill_dir_reset d03; reset_ns drill-labels; }
q_d03() { local D; D="$(dd d03)"; cat <<EOF
Namespace drill-labels:
  1. create 5 nginx pods: nginx-dev1, nginx-dev2, nginx-dev3 with label
     env=dev and nginx-prod1, nginx-prod2 with label env=prod
  2. add the label app=nginx to all five pods
  3. change the label of nginx-dev3 to env=uat
  4. write the pods with env=dev OR env=prod, with their labels shown,
     to $D/selected.txt
  5. write all pods with an ENV column (label as a column) to
     $D/env-column.txt
EOF
}
v_d03() {
  local D p e; D="$(dd d03)"
  for p in nginx-dev1:dev nginx-dev2:dev nginx-dev3:uat nginx-prod1:prod nginx-prod2:prod; do
    e="${p#*:}"; p="${p%%:*}"
    if exists_ns drill-labels "pod/$p"; then
      expect_eq "$p env" "$(lbl drill-labels "pod/$p" env)" "$e"
      expect_eq "$p app" "$(lbl drill-labels "pod/$p" app)" "nginx"
    else bad "pod $p not found"; fi
  done
  if expect_file "$D/selected.txt" "nginx-prod2"; then
    expect_file "$D/selected.txt" "nginx-dev1"
    expect_file_not "$D/selected.txt" "nginx-dev3"
    expect_file "$D/selected.txt" "app=nginx"
  fi
  expect_file "$D/env-column.txt" "ENV"
}
s_d03() { local D; D="$(dd d03)"; cat <<EOF
for i in 1 2 3; do k run nginx-dev\$i --image=nginx -l env=dev -n drill-labels; done   # Q83
for i in 1 2;   do k run nginx-prod\$i --image=nginx -l env=prod -n drill-labels; done
k label pod nginx-dev{1..3} nginx-prod{1..2} app=nginx -n drill-labels        # Q65
k label pod nginx-dev3 env=uat --overwrite -n drill-labels
k get po --show-labels -n drill-labels                                          # Q27/Q28
k get po -l 'env in (dev,prod)' --show-labels -n drill-labels > $D/selected.txt # Q84/Q30
k get po -L env -n drill-labels > $D/env-column.txt                             # Q64
k get po -l env=dev -n drill-labels                                             # Q29
EOF
}

# --- d04 configmaps ----------------------------------------------------------
add d04 config 150 k8s "ConfigMaps from a file and from literals" \
  "k create cm NAME --from-file=FILE / --from-literal=K=V; k get cm NAME -o yaml" \
  "Part 1 Q33 Q34 Q35 Q47 Q71"
setup_d04() { drill_dir_reset d04; reset_ns drill-cm; }
q_d04() { local D; D="$(dd d04)"; cat <<EOF
Namespace drill-cm:
  1. create the file $D/config.txt containing two lines
       key1=value1
       key2=value2
  2. create ConfigMap 'keyvalcfgmap' from that file (--from-file)
  3. create ConfigMap 'myconfigmap' with the literal appname=myapp
  4. write the YAML of keyvalcfgmap to $D/keyvalcfgmap.yaml
  5. list all ConfigMaps of the cluster to $D/all-cm.txt
EOF
}
v_d04() {
  local D; D="$(dd d04)"
  expect_file "$D/config.txt" "key2=value2"
  expect_exists drill-cm cm/keyvalcfgmap && expect_has "keyvalcfgmap key config.txt" "$(jp drill-cm cm/keyvalcfgmap '{.data.config\.txt}')" "key1=value1"
  expect_exists drill-cm cm/myconfigmap && expect_eq "myconfigmap appname" "$(jp drill-cm cm/myconfigmap '{.data.appname}')" "myapp"
  expect_file "$D/keyvalcfgmap.yaml" "kind: ConfigMap"
  expect_file "$D/all-cm.txt" "kube-root-ca.crt"
}
s_d04() { local D; D="$(dd d04)"; cat <<EOF
printf 'key1=value1\nkey2=value2\n' > $D/config.txt          # Q47 (cat > file <<EOF also fine)
k create cm keyvalcfgmap --from-file=$D/config.txt -n drill-cm   # Q71
k create cm myconfigmap --from-literal=appname=myapp -n drill-cm # Q34
k get cm keyvalcfgmap -o yaml -n drill-cm > $D/keyvalcfgmap.yaml # Q35
k get cm -A > $D/all-cm.txt                                       # Q33
EOF
}

# --- d05 serviceaccount & secret ---------------------------------------------
add d05 config 120 k8s "ServiceAccount and generic Secret" \
  "k create sa admin; k get sa admin -o yaml; k create secret generic NAME --from-literal=..." \
  "Part 1 Q44 Q45 Q72"
setup_d05() { drill_dir_reset d05; reset_ns drill-sec; }
q_d05() { local D; D="$(dd d05)"; cat <<EOF
Namespace drill-sec:
  1. create ServiceAccount 'admin'
  2. write its YAML to $D/admin-sa.yaml
  3. create secret 'mysecret' with user=myuser and password=mypassword
     (the PDF's 'correct' answer uses another name and swapped keys — wrong)
EOF
}
v_d05() {
  local D; D="$(dd d05)"
  expect_exists drill-sec sa/admin
  expect_file "$D/admin-sa.yaml" "kind: ServiceAccount"
  expect_exists drill-sec secret/mysecret || return
  expect_eq "user" "$(jp drill-sec secret/mysecret '{.data.user}' | base64 -d 2>/dev/null)" "myuser"
  expect_eq "password" "$(jp drill-sec secret/mysecret '{.data.password}' | base64 -d 2>/dev/null)" "mypassword"
}
s_d05() { local D; D="$(dd d05)"; cat <<EOF
k create sa admin -n drill-sec                                    # Q45
k get sa admin -o yaml -n drill-sec > $D/admin-sa.yaml            # Q44
k create secret generic mysecret --from-literal=user=myuser --from-literal=password=mypassword -n drill-sec   # Q72
EOF
}

# --- d06 probes & explain -----------------------------------------------------
add d06 probes 180 k8s "Liveness + readiness probes; kubectl explain" \
  'k run nginx --image=nginx --port=80 $do > p.yaml, add probes; k explain pod.spec.containers.livenessProbe' \
  "Part 1 Q36 Q43"
setup_d06() { drill_dir_reset d06; reset_ns drill-probe; }
q_d06() { local D; D="$(dd d06)"; cat <<EOF
Namespace drill-probe:
  1. write the documentation of all livenessProbe options (kubectl explain)
     to $D/explain.txt
  2. create pod 'nginx' (image nginx, containerPort 80) that
     • is checked for liveness at /healthz on port 80
     • only receives traffic while / on port 80 succeeds (readiness)
  (nginx has no /healthz, so this pod will restart — the PDF question
   doesn't care; in real life pick an endpoint that exists.)
EOF
}
v_d06() {
  local D; D="$(dd d06)"
  expect_file "$D/explain.txt" "httpGet"
  expect_exists drill-probe pod/nginx || return
  expect_eq "containerPort" "$(jp drill-probe pod/nginx "{$PC.ports[0].containerPort}")" "80"
  expect_eq "liveness path"  "$(jp drill-probe pod/nginx "{$PC.livenessProbe.httpGet.path}")" "/healthz"
  expect_eq "liveness port"  "$(jp drill-probe pod/nginx "{$PC.livenessProbe.httpGet.port}")" "80"
  expect_eq "readiness path" "$(jp drill-probe pod/nginx "{$PC.readinessProbe.httpGet.path}")" "/"
  expect_eq "readiness port" "$(jp drill-probe pod/nginx "{$PC.readinessProbe.httpGet.port}")" "80"
}
s_d06() { local D; D="$(dd d06)"; cat <<EOF
k explain pod.spec.containers.livenessProbe > $D/explain.txt     # Q36
k run nginx --image=nginx --port=80 -n drill-probe \$do > probe.yaml
vi probe.yaml
    livenessProbe:
      httpGet: {path: /healthz, port: 80}
    readinessProbe:
      httpGet: {path: /, port: 80}
k apply -f probe.yaml
k describe pod nginx -n drill-probe | grep -iE 'liveness|readiness'    # Q43
EOF
}

# --- d07 services & connectivity ---------------------------------------------
add d07 services 300 k8s "Pod, service, NodePort, connectivity test" \
  "k run --port --expose; k get po -o wide; jsonpath image; k delete svc + k expose --type=NodePort; k run tmp --rm -i --restart=Never --image=busybox -- wget -qO- URL" \
  "Part 1 Q38 Q39 Q40 Q42 Q61 Q62 Q78 Q79 Q80 Q81"
setup_d07() { drill_dir_reset d07; reset_ns drill-svc; }
q_d07() { local D; D="$(dd d07)"; cat <<EOF
Namespace drill-svc:
  1. create pod 'nginx', image nginx:1.17.4, port 80, AND a ClusterIP
     service 'nginx' for it (one command)
  2. write the pod's IP address only                -> $D/ip.txt
  3. write the pod's image, read with jsonpath
     (no describe)                                  -> $D/image.txt
  4. replace the service with a NodePort service 'nginx' on port 80
  5. from a temporary busybox pod (deleted when done) fetch
     http://nginx and save the page                 -> $D/index.html
EOF
}
v_d07() {
  local D ip; D="$(dd d07)"
  expect_exists drill-svc pod/nginx || return
  expect_eq "image" "$(jp drill-svc pod/nginx "{$PC.image}")" "nginx:1.17.4"
  ip="$(jp drill-svc pod/nginx '{.status.podIP}')"
  if [[ -n "$ip" ]]; then expect_eq "ip.txt" "$(fileval "$D/ip.txt")" "$ip"; else bad "pod has no IP yet"; fi   # ckx: ip.txt holds the Pod IP
  expect_eq "image.txt" "$(fileval "$D/image.txt")" "nginx:1.17.4"
  expect_exists drill-svc svc/nginx || return
  expect_eq "service type" "$(jp drill-svc svc/nginx '{.spec.type}')" "NodePort"
  expect_eq "service port" "$(jp drill-svc svc/nginx '{.spec.ports[0].port}')" "80"
  expect_file "$D/index.html" "Welcome to nginx"
  if kubectl -n drill-svc get pods --no-headers 2>/dev/null | grep -qv '^nginx '; then bad "temporary pod still exists — use --rm"; else ok "no temporary pod left"; fi
}
s_d07() { local D; D="$(dd d07)"; cat <<EOF
k run nginx --image=nginx:1.17.4 --port=80 --expose -n drill-svc                  # Q61
k describe po nginx -n drill-svc                                                  # Q79
k get po nginx -o wide -n drill-svc                                               # Q80
k get po nginx -n drill-svc -o jsonpath='{.status.podIP}' > $D/ip.txt
k get po nginx -n drill-svc -o jsonpath='{.spec.containers[].image}' > $D/image.txt   # Q62
k get po nginx --show-labels -n drill-svc; k get svc nginx -o wide -n drill-svc     # Q38
k delete svc nginx -n drill-svc                                                   # Q39 / Q42
k expose po nginx --port=80 --type=NodePort -n drill-svc
k run tmp --rm -i --restart=Never --image=$IMG_BUSYBOX -n drill-svc -- wget -qO- http://nginx > $D/index.html   # Q40 / Q81
EOF
}

# --- d08 default-deny network policy ------------------------------------------
add d08 networking 90 k8s "NetworkPolicy that denies all ingress" \
  "No imperative command: podSelector: {} + policyTypes: [Ingress] and no ingress rules" \
  "Part 1 Q41"
setup_d08() { reset_ns drill-netpol; }
q_d08() { echo "Create NetworkPolicy 'default-deny' in namespace drill-netpol that denies all ingress traffic to every pod."; }
v_d08() {
  expect_exists drill-netpol netpol/default-deny || return
  expect_eq "podSelector (all pods)" "$(jp drill-netpol netpol/default-deny '{.spec.podSelector}')" "{}"
  expect_has "policyTypes" "$(jp drill-netpol netpol/default-deny '{.spec.policyTypes[*]}')" "Ingress"
  case "$(jp drill-netpol netpol/default-deny '{.spec.ingress}')" in
    ""|"[]") ok "no ingress rules (deny all)" ;;
    *) bad "ingress rules present — deny-all has none" ;;
  esac
}
s_d08() { cat <<'EOF'
cat <<YAML | k apply -n drill-netpol -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny
spec:
  podSelector: {}
  policyTypes:
  - Ingress
YAML
EOF
}

# --- d09 PV & PVC --------------------------------------------------------------
add d09 storage 180 k8s "hostPath PersistentVolume and a claim (manual class)" \
  "Copy the PV/PVC examples from kubernetes.io docs; storageClassName must match on both" \
  "Part 1 Q31 Q32 Q48 Q49"
setup_d09() {
  drill_dir_reset d09; reset_ns drill-pv
  kubectl delete pv drill-pv-volume --ignore-not-found --wait=true --timeout=30s >/dev/null 2>&1
}
clean_d09() { kdel drill-pv pvc/task-pv-claim; kubectl delete pv drill-pv-volume --ignore-not-found --wait=false >/dev/null 2>&1; }
q_d09() { local D; D="$(dd d09)"; cat <<EOF
  1. create a hostPath PersistentVolume 'drill-pv-volume' (the PDF calls it
     task-pv-volume, renamed here so it doesn't clash with q18):
     10Gi, ReadWriteOnce, storageClassName manual, path /mnt/data
  2. create PersistentVolumeClaim 'task-pv-claim' in namespace drill-pv,
     at least 3Gi, ReadWriteOnce, that binds to it (status Bound)
  3. list the persistent volumes of the cluster -> $D/pv.txt
  (the PDF's Q49 then deletes both: PVC first, then PV — the trainer does
   that for you when you leave this task)
EOF
}
v_d09() {
  local D; D="$(dd d09)"
  expect_exists_cluster pv/drill-pv-volume || return
  expect_eq "PV capacity" "$(jpc pv/drill-pv-volume '{.spec.capacity.storage}')" "10Gi"
  expect_eq "PV storageClassName" "$(jpc pv/drill-pv-volume '{.spec.storageClassName}')" "manual"
  expect_eq "PV hostPath" "$(jpc pv/drill-pv-volume '{.spec.hostPath.path}')" "/mnt/data"
  expect_exists drill-pv pvc/task-pv-claim || return
  expect_eq "PVC phase" "$(jp drill-pv pvc/task-pv-claim '{.status.phase}')" "Bound"
  expect_eq "PVC volume" "$(jp drill-pv pvc/task-pv-claim '{.spec.volumeName}')" "drill-pv-volume"
  expect_file "$D/pv.txt" "drill-pv-volume"
}
s_d09() { local D; D="$(dd d09)"; cat <<EOF
cat <<'YAML' | k apply -f -
apiVersion: v1
kind: PersistentVolume
metadata:
  name: drill-pv-volume
  labels: {type: local}
spec:
  storageClassName: manual
  capacity: {storage: 10Gi}
  accessModes: [ReadWriteOnce]
  hostPath: {path: /mnt/data}
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: task-pv-claim
  namespace: drill-pv
spec:
  storageClassName: manual
  accessModes: [ReadWriteOnce]
  resources:
    requests: {storage: 3Gi}
YAML
k get pv > $D/pv.txt; k get pvc -n drill-pv          # Q31 / Q48
# Q49: k delete pvc task-pv-claim -n drill-pv && k delete pv drill-pv-volume
EOF
}

# --- d10 jobs & cronjobs ---------------------------------------------------------
add d10 jobs 240 k8s "Job with 10 completions, CronJob, YAML output" \
  'k create job ... $do > job.yaml (add completions: 10); k create cronjob ... --schedule="*/1 * * * *"; k get cj -o yaml' \
  "Part 1 Q50 Q51 Q69 Q76 Q77 Q88 Q95"
setup_d10() { drill_dir_reset d10; reset_ns drill-jobs; }
q_d10() { local D; D="$(dd d10)"; cat <<EOF
Namespace drill-jobs:
  1. write the YAML of a job 'hello-job' (image busybox, command
     echo "Hello I am from job") to $D/hello-job.yaml, edit it so the job
     runs 10 times ONE BY ONE, then create it from that file
     (the PDF's answer sets parallelism: 10 — that runs them all at once;
      'one by one' is completions: 10)
  2. save the logs of one of its pods            -> $D/job.log
  3. create CronJob 'date-job' (image busybox) that runs every minute:
       date; echo Hello from the Kubernetes cluster
  4. write the CronJob's YAML                    -> $D/date-job.yaml
EOF
}
v_d10() {
  local D par; D="$(dd d10)"
  expect_file "$D/hello-job.yaml" "kind: Job"
  if expect_exists drill-jobs job/hello-job; then
    expect_eq "completions" "$(jp drill-jobs job/hello-job '{.spec.completions}')" "10"
    par="$(jp drill-jobs job/hello-job '{.spec.parallelism}')"
    if [[ -z "$par" || "$par" == 1 ]]; then ok "parallelism 1 (one by one)"; else bad "parallelism is $par — one by one means 1"; fi
    expect_has "command" "$(jp drill-jobs job/hello-job "{$DC.command[*]} {$DC.args[*]}")" "Hello I am from job"
  fi
  expect_file "$D/job.log" "Hello I am from job"
  if expect_exists drill-jobs cronjob/date-job; then
    case "$(jp drill-jobs cronjob/date-job '{.spec.schedule}')" in
      "* * * * *"|"*/1 * * * *") ok "date-job runs every minute" ;;
      *) bad "date-job schedule is not every minute" ;;
    esac
    expect_has "date-job command" "$(jp drill-jobs cronjob/date-job "{$CC.command[*]} {$CC.args[*]}")" "Hello from the Kubernetes cluster"
  fi
  expect_file "$D/date-job.yaml" "kind: CronJob"
}
s_d10() { local D; D="$(dd d10)"; cat <<EOF
k create job hello-job --image=busybox -n drill-jobs \$do -- echo "Hello I am from job" > $D/hello-job.yaml   # Q88
vi $D/hello-job.yaml        # spec: completions: 10   (Q76)
k create -f $D/hello-job.yaml
k get job,po -n drill-jobs -w                                                     # Q76 / Q95
k logs \$(k get po -n drill-jobs -l job-name=hello-job -o name | head -1) -n drill-jobs > $D/job.log   # Q77
k create cronjob date-job --image=busybox --schedule="*/1 * * * *" -n drill-jobs -- sh -c 'date; echo Hello from the Kubernetes cluster'
k get cj date-job -o yaml -n drill-jobs > $D/date-job.yaml                       # Q50
# Q51: k delete job hello-job   Q69: k delete cj date-job (its jobs and pods go too)
EOF
}

# --- d11 deployments: update, history, pause/resume, hpa -------------------------
add d11 deployments 240 k8s "Deployment update, rollout history, pause/resume, HPA" \
  "k set image; k rollout history --revision=N; k rollout pause/resume; k autoscale deploy" \
  "Part 1 Q52 Q53 Q67 Q68 Q86 Q87 Q96"
setup_d11() {
  drill_dir_reset d11; reset_ns drill-deploy
  kubectl -n drill-deploy create deploy webapp --image=nginx:1.17.1 --replicas=5 >/dev/null 2>&1
}
q_d11() { local D; D="$(dd d11)"; cat <<EOF
Deployment 'webapp' (namespace drill-deploy) runs nginx:1.17.1 with 5 replicas.
  1. show it with its labels                      -> $D/webapp-labels.txt
  2. update the image to nginx:1.16.1
  3. save the rollout history                     -> $D/history.txt
     and the details of revision 2                -> $D/revision2.txt
  4. pause the rollout, then resume it
  5. autoscale it: min 5, max 10 replicas, target CPU 80%
EOF
}
v_d11() {
  local D; D="$(dd d11)"
  expect_exists drill-deploy deploy/webapp || return
  expect_file "$D/webapp-labels.txt" "app=webapp"
  expect_eq "image" "$(jp drill-deploy deploy/webapp "{$DC.image}")" "nginx:1.16.1"
  expect_file "$D/history.txt" "REVISION"
  expect_file "$D/revision2.txt" "nginx:1.16.1"
  if [[ "$(jp drill-deploy deploy/webapp '{.spec.paused}')" == true ]]; then bad "rollout is still paused — resume it"; else ok "rollout is not paused"; fi
  if expect_exists drill-deploy hpa/webapp; then
    expect_eq "hpa min" "$(jp drill-deploy hpa/webapp '{.spec.minReplicas}')" "5"
    expect_eq "hpa max" "$(jp drill-deploy hpa/webapp '{.spec.maxReplicas}')" "10"
    expect_eq "hpa cpu" "$(jp drill-deploy hpa/webapp '{.spec.metrics[0].resource.target.averageUtilization}{.spec.targetCPUUtilizationPercentage}')" "80"
  fi
}
s_d11() { local D; D="$(dd d11)"; cat <<EOF
k get deploy webapp --show-labels -n drill-deploy > $D/webapp-labels.txt     # Q67
k set image deploy/webapp nginx=nginx:1.16.1 -n drill-deploy                 # Q96
k rollout history deploy webapp -n drill-deploy > $D/history.txt
k rollout history deploy webapp --revision=2 -n drill-deploy > $D/revision2.txt   # Q87
k rollout pause deploy webapp -n drill-deploy
k rollout resume deploy webapp -n drill-deploy                               # Q68
k autoscale deploy webapp --min=5 --max=10 --cpu-percent=80 -n drill-deploy
# Q52: k delete deploy webapp; k delete hpa webapp   Q86: k get po -l app=webapp -w
# Q53: k delete po --all
EOF
}

# --- d12 emptyDir volume ------------------------------------------------------------
add d12 storage 180 k8s "emptyDir volume: data survives container, not pod" \
  'k run redis-storage --image=redis $do > r.yaml; add emptyDir volume + volumeMount; k exec ... -- sh -c "echo ... > file"' \
  "Part 1 Q70 Q89 Q94"
setup_d12() { reset_ns drill-vol; }
q_d12() { cat <<EOF
Namespace drill-vol:
  1. create pod 'redis-storage' (image redis) with a volume that lasts for
     the lifetime of the pod, mounted at /data/redis
  2. exec into it and create /data/redis/file.txt with the text
       This is called the file
  3. (no check) delete the pod and create it again from the same YAML —
     the file is gone. Why?
EOF
}
v_d12() {
  expect_exists drill-vol pod/redis-storage || return
  expect_set "emptyDir volume" "$(jp drill-vol pod/redis-storage '{.spec.volumes[*].emptyDir}')"
  expect_has "mountPath" "$(jp drill-vol pod/redis-storage "{$PC.volumeMounts[*].mountPath}")" "/data/redis"
  expect_eq "/data/redis/file.txt" "$(kubectl -n drill-vol exec redis-storage -- cat /data/redis/file.txt 2>/dev/null | tr -d '\r\n')" "This is called the file"
}
s_d12() { cat <<'EOF'
k run redis-storage --image=redis -n drill-vol $do > redis-storage.yaml
vi redis-storage.yaml
  spec:
    volumes:
    - name: data
      emptyDir: {}
    containers:
    - name: redis-storage
      image: redis
      volumeMounts:
      - {name: data, mountPath: /data/redis}
k apply -f redis-storage.yaml
k exec -it redis-storage -n drill-vol -- sh -c "echo 'This is called the file' > /data/redis/file.txt"
k exec redis-storage -n drill-vol -- cat /data/redis/file.txt        # Q89
# Q94: emptyDir lives as long as the POD — recreate the pod and the file is gone
EOF
}

# --- d13 ad-hoc pods and logs --------------------------------------------------------
add d13 pods 240 k8s "Ad-hoc pods: commands, logs, YAML with labels, --rm" \
  "k run NAME --image=I --restart=Never -- sh -c '...'; k logs; k run ... \$do > f.yaml; k run tmp --rm -i ..." \
  "Part 1 Q37 Q56 Q57 Q58 Q73 Q74 Q75"
setup_d13() { drill_dir_reset d13; reset_ns drill-adhoc; }
q_d13() { local D; D="$(dd d13)"; cat <<EOF
Namespace drill-adhoc:
  1. pod 'busybox' (image busybox, never restarted) running
       echo I am from busybox pod; sleep 3600
     save its logs                                -> $D/busybox-logs.txt
  2. pod 'hello' (image alpine) running
       while true; do echo 'Hi I am from Alpine'; sleep 5; done
     and follow its logs once (Ctrl-C to stop)
  3. generate the YAML of pod 'nginx' (image nginx, port 80, label
     app=my-nginx, never restarted) into $D/nginx.yaml, create it from
     the file
  4. run a busybox pod that echoes 'How are you' and is deleted right
     after it finishes; save the echo           -> $D/how.txt
EOF
}
v_d13() {
  local D; D="$(dd d13)"
  if expect_exists drill-adhoc pod/busybox; then
    expect_eq "busybox restartPolicy" "$(jp drill-adhoc pod/busybox '{.spec.restartPolicy}')" "Never"
    expect_file "$D/busybox-logs.txt" "I am from busybox pod"
  fi
  if expect_exists drill-adhoc pod/hello; then
    expect_has "hello image" "$(jp drill-adhoc pod/hello "{$PC.image}")" "alpine"
    expect_has "hello command" "$(jp drill-adhoc pod/hello "{$PC.command[*]} {$PC.args[*]}")" "Hi I am from Alpine"
  fi
  expect_file "$D/nginx.yaml" "app: my-nginx"
  if expect_exists drill-adhoc pod/nginx; then
    expect_eq "nginx label app" "$(lbl drill-adhoc pod/nginx app)" "my-nginx"
    expect_eq "nginx port" "$(jp drill-adhoc pod/nginx "{$PC.ports[0].containerPort}")" "80"
  fi
  expect_file "$D/how.txt" "How are you"
  if [[ "$(kubectl -n drill-adhoc get pods --no-headers 2>/dev/null | wc -l | tr -d ' ')" -le 3 ]]; then ok "no leftover temporary pod"; else bad "a temporary pod is still there — use --rm"; fi
}
s_d13() { local D; D="$(dd d13)"; cat <<EOF
k run busybox --image=busybox --restart=Never -n drill-adhoc -- /bin/sh -c "echo I am from busybox pod; sleep 3600"   # Q37
k logs busybox -n drill-adhoc > $D/busybox-logs.txt                                    # Q73
k run hello --image=alpine --restart=Never -n drill-adhoc -- /bin/sh -c "while true; do echo 'Hi I am from Alpine'; sleep 5; done"
k logs -f hello -n drill-adhoc                                                         # Q74
k run nginx --image=nginx --restart=Never --port=80 -l app=my-nginx -n drill-adhoc \$do > $D/nginx.yaml   # Q75
k create -f $D/nginx.yaml
k run tmp --image=busybox --restart=Never -i --rm -n drill-adhoc -- echo "How are you" > $D/how.txt     # Q56
# Q57: k delete po nginx  (or k delete -f nginx.yaml)
# Q58: '--export' was removed in kubectl 1.18; use k get po nginx -o yaml and
#      delete status / uid / resourceVersion / creationTimestamp yourself
EOF
}

# --- d14 metrics and events ------------------------------------------------------------
add d14 observability 180 k8s "kubectl top and events to files" \
  "k top pod POD --containers; k get events --sort-by=.metadata.creationTimestamp; k top pod -A --no-headers | sort ..." \
  "Part 1 Q54 Q92 Q93"
setup_d14() {
  drill_dir_reset d14; reset_ns drill-metrics
  kubectl -n drill-metrics apply -f - >/dev/null 2>&1 <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: busybox
spec:
  containers:
  - {name: busybox1, image: $IMG_BUSYBOX, command: ["sleep", "86400"]}
  - {name: busybox2, image: $IMG_BUSYBOX, command: ["sleep", "86400"]}
YAML
}
q_d14() { local D; D="$(dd d14)"; cat <<EOF
(needs metrics-server; metrics appear ~1 minute after a pod starts)
  1. CPU/memory of each container of pod 'busybox' in drill-metrics
                                                  -> $D/file.log
  2. all events of the cluster sorted by creation timestamp
                                                  -> $D/events.log
  3. the 3 pods (all namespaces) with the highest CPU usage, no header
                                                  -> $D/cpu-usage.txt
EOF
}
v_d14() {
  local D n; D="$(dd d14)"
  expect_file "$D/file.log" "busybox2"
  expect_file "$D/events.log"
  if [[ -s "$D/cpu-usage.txt" ]]; then
    n="$(grep -c . "$D/cpu-usage.txt")"
    if [[ "$n" == 3 ]]; then ok "cpu-usage.txt has 3 lines"; else bad "cpu-usage.txt has $n lines, expected 3"; fi
    expect_file_not "$D/cpu-usage.txt" "CPU(cores)"
  else bad "cpu-usage.txt is missing or empty"; fi
}
s_d14() { local D; D="$(dd d14)"; cat <<EOF
k top pod busybox --containers -n drill-metrics > $D/file.log                  # Q54
k get events -A --sort-by=.metadata.creationTimestamp > $D/events.log          # Q92
k top pod -A --no-headers --sort-by=cpu | head -3 > $D/cpu-usage.txt           # Q93
# PDF version: k top pod -A | sort --reverse --key 3 --numeric | head -3
EOF
}

# --- d15 node labels and nodeSelector ------------------------------------------------------
add d15 scheduling 150 k8s "Label a node, schedule a pod with nodeSelector" \
  'k label node NODE k=v; k run ... $do > p.yaml, add spec.nodeSelector; k describe po | grep -i node-selectors' \
  "Part 1 Q66 Q85"
setup_d15() {
  drill_dir_reset d15; reset_ns drill-node
  kubectl label nodes --all nodeName- >/dev/null 2>&1
  first_worker > "$STATE_DIR/d15_node"
}
clean_d15() { kubectl label nodes --all nodeName- >/dev/null 2>&1; }
q_d15() { local D node; D="$(dd d15)"; node="$(cat "$STATE_DIR/d15_node" 2>/dev/null)"; cat <<EOF
  1. label node '${node:-<worker>}' with nodeName=nginxnode
  2. create pod 'nginx' (image nginx) in namespace drill-node that is only
     scheduled on nodes labelled nodeName=nginxnode
  3. write the 'Node-Selectors' line of the pod's description
                                                  -> $D/node-selector.txt
(the label is removed again when you leave this task)
EOF
}
v_d15() {
  local D node; D="$(dd d15)"; node="$(cat "$STATE_DIR/d15_node" 2>/dev/null)"
  expect_eq "node $node label nodeName" "$(kubectl get node "$node" -o go-template='{{index .metadata.labels "nodeName"}}' 2>/dev/null)" "nginxnode"
  expect_exists drill-node pod/nginx || return
  expect_eq "nodeSelector" "$(jp drill-node pod/nginx '{.spec.nodeSelector.nodeName}')" "nginxnode"
  expect_eq "scheduled on" "$(jp drill-node pod/nginx '{.spec.nodeName}')" "$node"   # ckx: Pod nginx runs on the labelled node
  expect_file "$D/node-selector.txt" "nginxnode"
}
s_d15() { local D node; D="$(dd d15)"; node="$(cat "$STATE_DIR/d15_node" 2>/dev/null)"; cat <<EOF
k label node ${node:-<node>} nodeName=nginxnode                                  # Q66
k run nginx --image=nginx -n drill-node \$do > ns.yaml
vi ns.yaml     # spec:  nodeSelector: {nodeName: nginxnode}
k apply -f ns.yaml
k describe po nginx -n drill-node | grep -i node-selectors > $D/node-selector.txt   # Q85
EOF
}



###############################################################################
#   KILLER.SH CKAD SIMULATOR 2026 — Simulator A (ka01-ka17), B (kb01-kb17)
#  Built from the walkthrough summary "Killer.sh CKAD Simulator A and B 2026"
#  (17 questions each). Every scenario is rebuilt on your cluster and checked
#  against it. The simulator's /opt/course/<n>/ is $EXAM_DIR/killer-a/<n>/
#  (killer-b for B). Where the summary leaves out a name or value, a sensible
#  one is filled in and the question states it.
#  Namespaces used by several questions (neptune, titan, moon, aspen, default)
#  are never reset: each setup replaces only its own objects.
###############################################################################
KIMG_NGINX_OLD="nginx:1.27-alpine"
KIMG_NGINX_NEW="nginx:1.28-alpine"
kdir() {   # answer folder of a Killer.sh question
  case "${CKX_KILLER_LAYOUT:-}" in   # CK-X labs: the real simulator paths
    single) printf '/opt/course/%d' "$((10#${1:2}))" ;;
    split)  printf '/opt/course/%s%d' "${1:1:1}" "$((10#${1:2}))" ;;   # A and B in one lab
    *)      printf '%s/killer-%s/%d' "$EXAM_DIR" "${1:1:1}" "$((10#${1:2}))" ;;
  esac
}
kexam()  { printf '/opt/course/%d' "$((10#${1:2}))"; }       # path in the real simulator
kfresh() { rm -rf "$(kdir "$1")"; mkdir -p "$(kdir "$1")"; }
kset()   { printf '%s' "$3" > "$STATE_DIR/${1}_$2"; }
kget()   { cat "$STATE_DIR/${1}_$2" 2>/dev/null; }
addk() {   # id category target title hint
  local sim; sim="$(printf '%s' "${1:1:1}" | tr '[:lower:]' '[:upper:]')"
  add "$1" "$2" "$3" k8s "$4" "$5" "Killer.sh CKAD Simulator $sim 2026, question $((10#${1:2}))"
}
ctool() {   # container CLI on this machine
  if command -v docker >/dev/null 2>&1; then echo docker
  elif command -v podman >/dev/null 2>&1; then echo podman; fi
}
expect_ready() {   # ns deploy/name — all replicas ready
  local want ready
  want="$(jp "$1" "$2" '{.spec.replicas}')"; ready="$(jp "$1" "$2" '{.status.readyReplicas}')"
  if [[ -n "$want" && "${ready:-0}" == "$want" ]]; then ok "$2 ready ${ready:-0}/$want"
  else bad "$2 ready ${ready:-0}/${want:-?} (still starting? k -n $1 get pods)"; fi
}
svc_pod_names() {   # ns svc — names of the Pods the Service selector matches
  local sel
  sel="$(gt "$1" "svc/$2" '{{range $k,$v := .spec.selector}}{{$k}}={{$v}},{{end}}')"; sel="${sel%,}"
  [[ -n "$sel" ]] || return 0
  kubectl -n "$1" get pods -l "$sel" -o jsonpath='{.items[*].metadata.name}' 2>/dev/null
}
first_pod() {   # ns label-selector — name of one Running Pod
  kubectl -n "$1" get pods -l "$2" --field-selector=status.phase=Running \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null
}
wait_observed() {   # ns deploy/name — the controller has seen the latest change
  local i g o
  for ((i = 0; i < 20; i++)); do
    g="$(jp "$1" "$2" '{.metadata.generation}')"; o="$(jp "$1" "$2" '{.status.observedGeneration}')"
    [[ -n "$g" && "$g" == "$o" ]] && return 0
    sleep 0.5
  done
}

# --- A1 ---------------------------------------------------------------------
addk ka01 query 60 "Namespaces: save the list to a file" \
  "k get ns > FILE   (extra columns are fine)"
setup_ka01() { kfresh ka01; }
q_ka01() { cat <<EOF
The DevOps team would like to get the list of all Namespaces in the cluster.
Save the list to
    $(kdir ka01)/namespaces
    (simulator: $(kexam ka01)/namespaces)
Extra columns such as STATUS and AGE are fine.
EOF
}
v_ka01() {
  local f; f="$(kdir ka01)/namespaces"
  expect_file "$f" "kube-system" || return
  expect_file "$f" "kube-public"
  expect_file "$f" "default"
}
s_ka01() { echo "k get ns > $(kdir ka01)/namespaces"; }

# --- A2 ---------------------------------------------------------------------
addk ka02 deployments 240 "Deployment with memory requests/limits and a ServiceAccount" \
  'k -n neptune create deploy neptune-10ab --image=httpd:2-alpine --replicas=3 $do > d.yaml; rename the container, add resources and serviceAccountName'
setup_ka02() {
  ensure_ns neptune
  kubectl -n neptune create sa neptune-sa-v2 >/dev/null 2>&1 || true
  kdel neptune deploy/neptune-10ab
}
q_ka02() { cat <<EOF
In Namespace neptune create a Deployment named neptune-10ab with
  • 3 replicas, image httpd:2-alpine
  • container name neptune-pod-10ab
  • memory request 20Mi and memory limit 50Mi
  • ServiceAccount neptune-sa-v2 (already exists)
All Pods should be running.
EOF
}
v_ka02() {
  local d=deploy/neptune-10ab
  expect_exists neptune $d || return
  expect_eq "replicas" "$(jp neptune $d '{.spec.replicas}')" "3"
  expect_eq "container name" "$(jp neptune $d "{$DC.name}")" "neptune-pod-10ab"
  expect_eq "image" "$(jp neptune $d "{$DC.image}")" "httpd:2-alpine"
  expect_eq "requests.memory" "$(jp neptune $d "{$DC.resources.requests.memory}")" "20Mi"
  expect_eq "limits.memory" "$(jp neptune $d "{$DC.resources.limits.memory}")" "50Mi"
  expect_eq "serviceAccountName" "$(jp neptune $d '{.spec.template.spec.serviceAccountName}')" "neptune-sa-v2"
  expect_ready neptune $d
}
s_ka02() { cat <<'EOF'
k -n neptune create deploy neptune-10ab --image=httpd:2-alpine --replicas=3 $do > neptune-10ab.yaml
vi neptune-10ab.yaml     # in spec.template.spec:
      serviceAccountName: neptune-sa-v2
      containers:
      - name: neptune-pod-10ab
        image: httpd:2-alpine
        resources:
          requests:
            memory: 20Mi
          limits:
            memory: 50Mi
k apply -f neptune-10ab.yaml
k -n neptune get deploy neptune-10ab
EOF
}

# --- A3 ---------------------------------------------------------------------
addk ka03 jobs 300 "Job template: completions, parallelism, Pod label" \
  'k -n neptune create job neb-new-job --image=busybox:1 $do -- sh -c "sleep 2 && echo done" > FILE; add completions + parallelism, rename the container, label the Pod template'
setup_ka03() { kfresh ka03; ensure_ns neptune; kdel neptune job/neb-new-job; }
q_ka03() { cat <<EOF
Team Neptune needs a Job template located at
    $(kdir ka03)/job.yaml
    (simulator: $(kexam ka03)/job.yaml)
The Job should
  • run image busybox:1 and execute   sleep 2 && echo done
  • be in Namespace neptune, run 3 times in total, 2 runs in parallel
  • be named neb-new-job, container named neb-new-job-container
  • label each Pod   id: awesome-job
Start the Job and check its history: there should be 3 completions.
EOF
}
v_ka03() {
  local j=job/neb-new-job c s
  expect_file "$(kdir ka03)/job.yaml" "kind: Job"
  expect_exists neptune $j || return
  expect_eq "completions" "$(jp neptune $j '{.spec.completions}')" "3"
  expect_eq "parallelism" "$(jp neptune $j '{.spec.parallelism}')" "2"
  expect_eq "container name" "$(jp neptune $j "{$DC.name}")" "neb-new-job-container"
  expect_has "image" "$(jp neptune $j "{$DC.image}")" "busybox"
  c="$(norm "$(jp neptune $j "{$DC.command[*]} {$DC.args[*]}")")"
  expect_has "command" "$c" "sleep 2"
  expect_has "command" "$c" "echo done"
  expect_eq "Pod label id" "$(tlbl neptune $j id)" "awesome-job"
  s="$(jp neptune $j '{.status.succeeded}')"
  if [[ "$s" == 3 ]]; then ok "3 completions"; else bad "completions so far: ${s:-0}/3 (k -n neptune get job,pod)"; fi
}
s_ka03() { cat <<EOF
k -n neptune create job neb-new-job --image=busybox:1 \$do -- sh -c "sleep 2 && echo done" > $(kdir ka03)/job.yaml
vi $(kdir ka03)/job.yaml
spec:
  completions: 3
  parallelism: 2
  template:
    metadata:
      labels:
        id: awesome-job
    spec:
      containers:
      - name: neb-new-job-container
        ...
k apply -f $(kdir ka03)/job.yaml
k -n neptune get job,pod        # COMPLETIONS 3/3
EOF
}

# --- A4 ---------------------------------------------------------------------
addk ka04 deployments 240 "Blue/green: new image for green, Service only to blue" \
  "k -n venus get pod --show-labels; add version: blue to the Service selector; k -n venus set image deploy/web-green nginx=IMAGE"
setup_ka04() {
  local c
  reset_ns venus
  for c in blue green; do
    kubectl -n venus apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-$c
spec:
  replicas: 2
  selector:
    matchLabels: {app: web, version: $c}
  template:
    metadata:
      labels: {app: web, version: $c}
    spec:
      containers:
      - name: nginx
        image: $KIMG_NGINX_OLD
        ports:
        - containerPort: 80
YAML
  done
  kubectl -n venus apply -f - >/dev/null 2>&1 <<'YAML'
apiVersion: v1
kind: Service
metadata:
  name: web-svc
spec:
  selector: {app: web}
  ports:
  - port: 80
    targetPort: 80
YAML
}
q_ka04() { cat <<EOF
In Namespace venus the Service web-svc sends traffic to the Pods of both
Deployments web-blue and web-green.
  1. Update the nginx container of Deployment web-green to the newer image
     $KIMG_NGINX_NEW   (the simulator uses nginx:1.31-alpine)
  2. Change Service web-svc so it routes traffic ONLY to the Pods of web-blue.
Don't change Deployment web-blue.
EOF
}
v_ka04() {
  local names p n=0 wrong=0
  expect_exists venus deploy/web-green || return
  expect_eq "web-green image" "$(cjpd venus deploy/web-green nginx '.image')" "$KIMG_NGINX_NEW"
  expect_eq "web-blue image (unchanged)" "$(cjpd venus deploy/web-blue nginx '.image')" "$KIMG_NGINX_OLD"
  expect_exists venus svc/web-svc || return
  names="$(svc_pod_names venus web-svc)"
  for p in $names; do
    n=$((n + 1))
    [[ "$(lbl venus "pod/$p" version)" == blue ]] || wrong=$((wrong + 1))
  done
  if (( n > 0 && wrong == 0 )); then ok "web-svc selects only web-blue Pods ($n)"
  else bad "web-svc selects $n Pods, $wrong of them not from web-blue"; fi
}
s_ka04() { cat <<EOF
k -n venus get pod --show-labels          # version=blue / version=green
k -n venus set image deploy/web-green nginx=$KIMG_NGINX_NEW
k -n venus edit svc web-svc               # spec.selector: add  version: blue
# or: k -n venus patch svc web-svc -p '{"spec":{"selector":{"version":"blue"}}}'
k -n venus describe svc web-svc           # Endpoints: only web-blue Pod IPs
EOF
}

# --- A5 ---------------------------------------------------------------------
addk ka05 rbac 180 "ServiceAccount token from its Secret" \
  "k -n neptune get secret (TYPE kubernetes.io/service-account-token); jsonpath '{.data.token}' | base64 -d > FILE"
setup_ka05() {
  kfresh ka05; ensure_ns neptune
  kubectl -n neptune create sa neptune-sa-v2 >/dev/null 2>&1 || true
  kdel neptune secret/neptune-secret-1 secret/neptune-secret-2
  kubectl -n neptune apply -f - >/dev/null 2>&1 <<'YAML'
apiVersion: v1
kind: Secret
metadata:
  name: neptune-secret-1
  annotations:
    kubernetes.io/service-account.name: neptune-sa-v2
type: kubernetes.io/service-account-token
---
apiVersion: v1
kind: Secret
metadata:
  name: neptune-secret-2
type: Opaque
stringData:
  token: this-is-not-the-service-account-token
YAML
}
q_ka05() { cat <<EOF
Team Neptune has its own ServiceAccount named neptune-sa-v2 in Namespace
neptune. A coworker needs the token from the Secret that belongs to that
ServiceAccount. Write the base64 decoded token to
    $(kdir ka05)/token
    (simulator: $(kexam ka05)/token)
EOF
}
v_ka05() {
  local f raw tok; f="$(kdir ka05)/token"
  raw="$(jp neptune secret/neptune-secret-1 '{.data.token}')"
  tok="$(printf '%s' "$raw" | base64 -d 2>/dev/null)"
  [[ -n "$tok" ]] || { bad "Secret neptune-secret-1 has no token yet — type reset"; return; }   # ckx: Secret neptune-secret-1 holds a token
  [[ -s "$f" ]] || { bad "$f is missing or empty"; return; }   # ckx: the token file exists
  if [[ "$(tr -d '\r\n' < "$f")" == "$tok" ]]; then ok "token file holds the decoded ServiceAccount token"
  elif grep -qF "$raw" "$f"; then bad "token file holds the base64 ENCODED token — decode it (base64 -d)"
  else bad "token file doesn't match the token of the ServiceAccount's Secret"; fi
}
s_ka05() { cat <<EOF
k -n neptune get secret                    # TYPE kubernetes.io/service-account-token
k -n neptune get secret neptune-secret-1 -o yaml     # annotation .../service-account.name: neptune-sa-v2
k -n neptune get secret neptune-secret-1 -o jsonpath='{.data.token}' | base64 -d > $(kdir ka05)/token
EOF
}

# --- A6 ---------------------------------------------------------------------
addk ka06 deployments 240 "RollingUpdate maxSurge 2 / maxUnavailable 0 + new env value" \
  "k -n mercury edit deploy cassini (spec.strategy.rollingUpdate + the env value), or k patch + k set env"
setup_ka06() {
  reset_ns mercury
  kubectl -n mercury apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: cassini
spec:
  replicas: 4
  selector:
    matchLabels: {app: cassini}
  strategy:
    type: RollingUpdate
    rollingUpdate: {maxSurge: 25%, maxUnavailable: 25%}
  template:
    metadata:
      labels: {app: cassini}
    spec:
      containers:
      - name: cassini
        image: $IMG_BUSYBOX
        command: ["sh", "-c", "echo running version \$VERSION; sleep 1d"]
        env:
        - name: VERSION
          value: "1"
YAML
}
q_ka06() { cat <<EOF
In Namespace mercury, Deployment cassini runs 4 replicas.
  1. Change its update strategy so a rollout may start up to 2 extra Pods
     and never has a Pod unavailable (maxSurge 2, maxUnavailable 0).
  2. Trigger a rollout by setting the container's environment variable
     VERSION to 2.
EOF
}
v_ka06() {
  local d=deploy/cassini ms mu rev
  expect_exists mercury $d || return
  expect_eq "strategy type" "$(jp mercury $d '{.spec.strategy.type}')" "RollingUpdate"
  ms="$(jp mercury $d '{.spec.strategy.rollingUpdate.maxSurge}')"
  mu="$(jp mercury $d '{.spec.strategy.rollingUpdate.maxUnavailable}')"
  if [[ "$ms" == 2 ]]; then ok "maxSurge = 2"; else bad "maxSurge: expected 2, got '${ms:-<empty>}'"; fi
  if [[ "$mu" == 0 || "$mu" == 0% ]]; then ok "maxUnavailable = $mu"; else bad "maxUnavailable: expected 0, got '${mu:-<empty>}'"; fi
  expect_eq "env VERSION" "$(jp mercury $d "{$DC.env[?(@.name==\"VERSION\")].value}")" "2"
  rev="$(jp mercury $d '{.metadata.annotations.deployment\.kubernetes\.io/revision}')"
  if [[ "$rev" =~ ^[0-9]+$ ]] && (( rev >= 2 )); then ok "rollout happened (revision $rev)"; else bad "no new rollout (revision ${rev:-?})"; fi
  expect_ready mercury $d
}
s_ka06() { cat <<'EOF'
k -n mercury patch deploy cassini -p '{"spec":{"strategy":{"rollingUpdate":{"maxSurge":2,"maxUnavailable":0}}}}'
k -n mercury set env deploy/cassini VERSION=2
k -n mercury rollout status deploy/cassini
# or all in one: k -n mercury edit deploy cassini  (strategy + env value "2")
EOF
}

# --- A7 ---------------------------------------------------------------------
addk ka07 pods 300 "Move a Pod to another Namespace" \
  "k -n saturn get pod -o yaml | grep -i -B20 my-happy-shop; export the YAML, change the namespace, drop status/uid/resourceVersion, create, delete the old one"
setup_ka07() {
  local i d teams=(alpha bravo charlie delta echo foxtrot) docs=""
  reset_ns saturn; ensure_ns neptune; kdel neptune pod/webserver-sat-003
  for i in 1 2 3 4 5 6; do
    if (( i == 3 )); then d="this is the server for the E-Commerce System my-happy-shop"
    else d="this is the server for team ${teams[i-1]}"; fi
    docs+="---
apiVersion: v1
kind: Pod
metadata:
  name: webserver-sat-00$i
  labels: {id: webserver-sat-00$i}
  annotations:
    description: \"$d\"
spec:
  containers:
  - name: webserver-sat
    image: $IMG_BUSYBOX
    command: [\"sh\", \"-c\", \"mkdir -p /www && echo sat-00$i > /www/index.html && exec httpd -f -p 80 -h /www\"]
"
  done
  printf '%s' "$docs" | kubectl -n saturn apply -f - >/dev/null 2>&1
}
q_ka07() { cat <<EOF
The board of Team Neptune decided to take over control of one E-Commerce
webserver from Team Saturn. The administrator who once set up this
webserver is no longer part of the organisation. All information you could
get was that the E-Commerce system is called my-happy-shop.

Search for the correct Pod in Namespace saturn and move it to Namespace
neptune. It doesn't matter if you shut it down and spin it up again; it
probably has other Pods running in parallel.
EOF
}
v_ka07() {
  local n
  expect_exists neptune pod/webserver-sat-003 || return
  expect_has "annotation description" "$(gt neptune pod/webserver-sat-003 '{{with .metadata.annotations}}{{index . "description"}}{{end}}')" "my-happy-shop"
  if exists_ns saturn pod/webserver-sat-003; then bad "webserver-sat-003 still exists in saturn"; else ok "webserver-sat-003 removed from saturn"; fi
  n="$(kubectl -n saturn get pods --no-headers 2>/dev/null | wc -l | tr -d ' ')"
  expect_eq "other Pods in saturn untouched" "$n" "5"
  expect_running neptune pod/webserver-sat-003
}
s_ka07() { cat <<'EOF'
k -n saturn get pod -o yaml | grep -i -B20 my-happy-shop     # -> webserver-sat-003
k -n saturn get pod webserver-sat-003 -o yaml > 7_webserver-sat-003.yaml
vi 7_webserver-sat-003.yaml
#   metadata.namespace: neptune
#   delete status:, metadata.uid, resourceVersion, creationTimestamp
k apply -f 7_webserver-sat-003.yaml
k -n saturn delete pod webserver-sat-003 $now
k -n neptune get pod webserver-sat-003
EOF
}

# --- A8 ---------------------------------------------------------------------
addk ka08 probes 180 "Startup probe for a slow-starting Deployment" \
  "k -n ceres edit deploy slow-starter: startupProbe with httpGet path / port 80 and initialDelaySeconds 10"
setup_ka08() {
  reset_ns ceres
  kubectl -n ceres apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: slow-starter
spec:
  replicas: 1
  selector:
    matchLabels: {app: slow-starter}
  template:
    metadata:
      labels: {app: slow-starter}
    spec:
      containers:
      - name: slow-starter
        image: $KIMG_NGINX_OLD
        command: ["sh", "-c", "sleep 10 && exec nginx -g 'daemon off;'"]
        ports:
        - containerPort: 80
YAML
}
q_ka08() { cat <<EOF
Deployment slow-starter in Namespace ceres needs about 10 seconds to boot.
Add a probe that only runs while the container is starting:
  • HTTP GET on path / port 80
  • first check after an initial delay of 10 seconds
The Pod must become ready.
EOF
}
v_ka08() {
  local d=deploy/slow-starter
  expect_exists ceres $d || return
  expect_eq "startupProbe path" "$(jp ceres $d "{$DC.startupProbe.httpGet.path}")" "/"
  expect_eq "startupProbe port" "$(jp ceres $d "{$DC.startupProbe.httpGet.port}")" "80"
  expect_eq "startupProbe initialDelaySeconds" "$(jp ceres $d "{$DC.startupProbe.initialDelaySeconds}")" "10"
  expect_ready ceres $d
}
s_ka08() { cat <<'EOF'
k -n ceres edit deploy slow-starter      # under the container:
        startupProbe:
          httpGet:
            path: /
            port: 80
          initialDelaySeconds: 10
k -n ceres rollout status deploy slow-starter
EOF
}

# --- A9 ---------------------------------------------------------------------
addk ka09 deployments 360 "Convert a Pod into a Deployment" \
  "Copy the Pod YAML into a Deployment: selector.matchLabels = template labels, replicas 3, container securityContext; then delete the Pod"
setup_ka09() {
  kfresh ka09; reset_ns pluto
  cat > "$(kdir ka09)/holy-api-pod.yaml" <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: holy-api
  namespace: pluto
  labels:
    id: holy-api
spec:
  volumes:
  - name: cache-volume1
    emptyDir: {}
  containers:
  - name: holy-api-container
    image: $KIMG_NGINX_OLD
    env:
    - name: CACHE_KEY_1
      value: "b&MTCi0=[T66RXm!jO@"
    volumeMounts:
    - name: cache-volume1
      mountPath: /cache1
YAML
  kubectl apply -f "$(kdir ka09)/holy-api-pod.yaml" >/dev/null 2>&1
}
q_ka09() { cat <<EOF
In Namespace pluto there is a single Pod named holy-api. It has been
working okay for a while, but Team Pluto needs it to be more reliable.
Convert the Pod into a Deployment named holy-api with 3 replicas and delete
the single Pod once done. The raw Pod template file is at
    $(kdir ka09)/holy-api-pod.yaml
In addition, the new Deployment should set  privileged: false  in the
security context on container level.
Save the Deployment YAML to
    $(kdir ka09)/holy-api-deployment.yaml
EOF
}
v_ka09() {
  local d=deploy/holy-api
  expect_file "$(kdir ka09)/holy-api-deployment.yaml" "kind: Deployment"
  expect_exists pluto $d || return
  expect_eq "replicas" "$(jp pluto $d '{.spec.replicas}')" "3"
  expect_eq "Pod template label id" "$(tlbl pluto $d id)" "holy-api"
  expect_has "image" "$(jp pluto $d "{$DC.image}")" "nginx"
  expect_set "env CACHE_KEY_1 kept" "$(jp pluto $d "{$DC.env[?(@.name==\"CACHE_KEY_1\")].value}")"
  expect_eq "securityContext.privileged" "$(jp pluto $d "{$DC.securityContext.privileged}")" "false"
  if exists_ns pluto pod/holy-api; then bad "the single Pod holy-api still exists"; else ok "single Pod holy-api deleted"; fi
  expect_ready pluto $d
}
s_ka09() { cat <<EOF
cp $(kdir ka09)/holy-api-pod.yaml $(kdir ka09)/holy-api-deployment.yaml
vi $(kdir ka09)/holy-api-deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: holy-api
  namespace: pluto
spec:
  replicas: 3
  selector:
    matchLabels:
      id: holy-api
  template:
    metadata:
      labels:
        id: holy-api
    spec:              # the Pod's spec, indented two more levels
      volumes: ...
      containers:
      - name: holy-api-container
        ...
        securityContext:
          privileged: false
k apply -f $(kdir ka09)/holy-api-deployment.yaml
k -n pluto delete pod holy-api \$now
EOF
}

# --- A10 --------------------------------------------------------------------
addk ka10 troubleshooting 240 "Crashed container logs + ephemeral debug container" \
  "k -n triton logs mystery-pod -c app --previous > FILE; k -n triton debug mystery-pod --image=busybox:1 --container=debugger -- sleep 30d"
setup_ka10() {
  local code
  kfresh ka10; reset_ns triton
  code="E$(( RANDOM % 900 + 100 ))-$(( RANDOM % 9000 + 1000 ))"; kset ka10 code "$code"
  kubectl -n triton apply -f - >/dev/null 2>&1 <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: mystery-pod
spec:
  containers:
  - name: app
    image: $IMG_BUSYBOX
    command: ["sh", "-c", "echo starting mystery app; echo 'FATAL: cannot open /etc/mystery/app.conf (error $code)'; exit 1"]
  - name: helper
    image: $IMG_BUSYBOX
    command: ["sleep", "1d"]
YAML
}
q_ka10() { cat <<EOF
Pod mystery-pod in Namespace triton keeps crashing.
  1. Write the logs of the crashed container app (its previous run) to
       $(kdir ka10)/error.log
  2. Attach an ephemeral debug container to the Pod with kubectl debug:
     image busybox:1, container name debugger, command  sleep 30d
     (in the walkthrough the name was left to kubectl and that check failed)
EOF
}
v_ka10() {
  local p=pod/mystery-pod names
  expect_file "$(kdir ka10)/error.log" "$(kget ka10 code)"
  names="$(jp triton $p '{.spec.ephemeralContainers[*].name}')"
  if [[ " $names " == *" debugger "* ]]; then ok "ephemeral container 'debugger' added"
  else bad "no ephemeral container named debugger (have: ${names:-none}) — use --container=debugger"; return; fi
  expect_has "debugger image" "$(jp triton $p '{.spec.ephemeralContainers[?(@.name=="debugger")].image}')" "busybox"
  expect_has "debugger command" "$(norm "$(jp triton $p '{.spec.ephemeralContainers[?(@.name=="debugger")].command[*]} {.spec.ephemeralContainers[?(@.name=="debugger")].args[*]}')")" "sleep 30d"
}
s_ka10() { cat <<EOF
k -n triton get pod mystery-pod           # CrashLoopBackOff, RESTARTS > 0
k -n triton logs mystery-pod -c app --previous > $(kdir ka10)/error.log
k -n triton debug mystery-pod --image=busybox:1 --container=debugger -- sleep 30d
k -n triton get pod mystery-pod -o jsonpath='{.spec.ephemeralContainers[*].name}'
EOF
}

# --- A11 --------------------------------------------------------------------
addk ka11 containers 480 "Docker/Podman: Dockerfile, build, push, run, logs, load" \
  "docker build -t TAG DIR; docker push TAG; docker run -d --name sun-cipher TAG; docker logs sun-cipher > FILE; docker load -i FILE.tar"
KA11_ID="5b9c1065-e39d-4a43-a04a-e59bcea3e03f"
setup_ka11() {
  local d t; d="$(kdir ka11)"; t="$(ctool)"
  kfresh ka11; mkdir -p "$d/image"
  cat > "$d/image/Dockerfile" <<'DOCKER'
FROM busybox:1
ARG SUN_CIPHER_ID
ENV SUN_CIPHER_ID=${SUN_CIPHER_ID}
CMD ["sh", "-c", "while true; do echo \"sun-cipher running, SUN_CIPHER_ID: $SUN_CIPHER_ID\"; sleep 5; done"]
DOCKER
  [[ -n "$t" ]] || return 0
  "$t" rm -f sun-cipher >/dev/null 2>&1
  "$t" rmi -f localhost:5000/sun-cipher:v1 ckad.local/moon-image:v1 >/dev/null 2>&1
  # the archive to load in step 6
  "$t" pull busybox:1 >/dev/null 2>&1 \
    && "$t" tag busybox:1 ckad.local/moon-image:v1 >/dev/null 2>&1 \
    && "$t" save -o "$d/moon-image.tar" ckad.local/moon-image:v1 >/dev/null 2>&1
  "$t" rmi ckad.local/moon-image:v1 >/dev/null 2>&1
  # a local registry for step 3 (removed by --cleanup)
  if ! "$t" ps --format '{{.Names}}' 2>/dev/null | grep -qx ckad-trainer-registry; then
    "$t" rm -f ckad-trainer-registry >/dev/null 2>&1
    "$t" run -d --name ckad-trainer-registry -p 5000:5000 registry:2 >/dev/null 2>&1 || true
  fi
}
q_ka11() {
  local t; t="$(ctool)"
  [[ -n "${CKX_LAB:-}" ]] || cat <<EOF
(Needs docker or podman on this machine — found: ${t:-none}. Termux has
 neither: do this one on your computer, then type reset there.)
EOF
  cat <<EOF
There are files to build a container image in
    $(kdir ka11)/image
  1. Change the Dockerfile: the environment variable SUN_CIPHER_ID must be
     set to the hardcoded value  $KA11_ID
  2. Build the image and tag it  localhost:5000/sun-cipher:v1
     (simulator: registry.killer.sh:5000/sun-cipher:v1-docker)
  3. Push it to the registry at localhost:5000 (started for this task)
  4. Run a detached container from the image, named sun-cipher
  5. Write the container's logs to  $(kdir ka11)/logs
  6. Load the image archive  $(kdir ka11)/moon-image.tar  into the local
     image store
EOF
}
v_ka11() {
  local d t; d="$(kdir ka11)"; t="$(ctool)"
  [[ -n "$t" ]] || { bad "docker/podman not found on this machine — do this task where one is installed"; return; }   # ckx: docker available
  if grep -qE "^ENV +SUN_CIPHER_ID[= ]+\"?$KA11_ID" "$d/image/Dockerfile" 2>/dev/null; then ok "Dockerfile: SUN_CIPHER_ID hardcoded"
  else bad "Dockerfile: no  ENV SUN_CIPHER_ID=$KA11_ID  line"; fi
  if "$t" image inspect localhost:5000/sun-cipher:v1 >/dev/null 2>&1; then ok "image localhost:5000/sun-cipher:v1 built"
  else bad "image localhost:5000/sun-cipher:v1 not found ($t images)"; fi
  if ! command -v curl >/dev/null 2>&1; then info "curl not installed — push not checked"
  elif curl -fsS --max-time 3 http://localhost:5000/v2/sun-cipher/tags/list 2>/dev/null | grep -q '"v1"'; then ok "pushed to localhost:5000"
  elif curl -fsS --max-time 3 http://localhost:5000/v2/ >/dev/null 2>&1; then bad "registry localhost:5000 has no sun-cipher:v1 — push it"
  else info "no registry reachable at localhost:5000 — push not checked"; fi
  if [[ "$("$t" inspect -f '{{.State.Running}}' sun-cipher 2>/dev/null)" == true ]]; then ok "container sun-cipher is running"
  else bad "container sun-cipher is not running"; fi
  expect_has "container image" "$("$t" inspect -f '{{.Config.Image}}' sun-cipher 2>/dev/null)" "sun-cipher"
  expect_file "$d/logs" "$KA11_ID"
  if "$t" image inspect ckad.local/moon-image:v1 >/dev/null 2>&1; then ok "archive loaded (ckad.local/moon-image:v1)"
  else bad "image from moon-image.tar not in the local store"; fi
}
s_ka11() { cat <<EOF
cd $(kdir ka11)/image
vi Dockerfile         # ENV SUN_CIPHER_ID=$KA11_ID
docker build -t localhost:5000/sun-cipher:v1 .
docker push localhost:5000/sun-cipher:v1          # podman: --tls-verify=false
docker run -d --name sun-cipher localhost:5000/sun-cipher:v1
docker logs sun-cipher > $(kdir ka11)/logs
docker load -i $(kdir ka11)/moon-image.tar
docker images | grep moon-image
EOF
}

# --- A12 --------------------------------------------------------------------
addk ka12 services 240 "Ingress with two paths, existing IngressClass" \
  'k get ingressclass; k -n titan create ingress titan-ingress --class=traefik --rule="/app1*=app1:80" --rule="/app2*=app2:8080"'
setup_ka12() {
  local a port docs=""
  ensure_ns titan
  kdel titan ingress/titan-ingress deploy/app1 svc/app1 deploy/app2 svc/app2
  # The simulator has a Traefik controller. Here only the IngressClass object
  # is created, so the Ingress can be written and checked (no traffic flows).
  if ! kubectl get ingressclass traefik >/dev/null 2>&1; then
    kubectl apply -f - >/dev/null 2>&1 <<'YAML'
apiVersion: networking.k8s.io/v1
kind: IngressClass
metadata:
  name: traefik
  labels: {ckad-exam-trainer: "true"}
spec:
  controller: traefik.io/ingress-controller
YAML
  fi
  for a in app1:80 app2:8080; do
    port="${a#*:}"; a="${a%%:*}"
    docs+="---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $a
spec:
  replicas: 1
  selector:
    matchLabels: {app: $a}
  template:
    metadata:
      labels: {app: $a}
    spec:
      containers:
      - name: $a
        image: $IMG_BUSYBOX
        command: [\"sh\", \"-c\", \"mkdir -p /www && echo this is $a > /www/index.html && exec httpd -f -p 80 -h /www\"]
---
apiVersion: v1
kind: Service
metadata:
  name: $a
spec:
  selector: {app: $a}
  ports:
  - port: $port
    targetPort: 80
"
  done
  printf '%s' "$docs" | kubectl -n titan apply -f - >/dev/null 2>&1
}
q_ka12() { cat <<EOF
In Namespace titan there are two Services: app1 (port 80) and app2
(port 8080). Create an Ingress named titan-ingress that uses the existing
IngressClass traefik and routes
  • path /app1 (pathType Prefix) to Service app1 port 80
  • path /app2 (pathType Prefix) to Service app2 port 8080
No host is needed.
(This cluster has no Traefik controller, so curl through the Ingress won't
 answer here — the check reads the Ingress.)
EOF
}
v_ka12() {
  local i=ingress/titan-ingress r path svc port
  expect_exists titan $i || return
  expect_eq "ingressClassName" "$(jp titan $i '{.spec.ingressClassName}')" "traefik"
  for r in /app1:app1:80 /app2:app2:8080; do
    IFS=: read -r path svc port <<< "$r"
    expect_eq "$path → Service" "$(jp titan $i "{.spec.rules[*].http.paths[?(@.path==\"$path\")].backend.service.name}")" "$svc"
    expect_eq "$path → port" "$(jp titan $i "{.spec.rules[*].http.paths[?(@.path==\"$path\")].backend.service.port.number}")" "$port"
    expect_eq "$path pathType" "$(jp titan $i "{.spec.rules[*].http.paths[?(@.path==\"$path\")].pathType}")" "Prefix"
  done
}
s_ka12() { cat <<'EOF'
k get ingressclass
k -n titan create ingress titan-ingress --class=traefik \
  --rule="/app1*=app1:80" --rule="/app2*=app2:8080"     # '*' = pathType Prefix
k -n titan get ingress titan-ingress -o yaml
# YAML instead: spec.ingressClassName: traefik, rules[0].http.paths:
#   - path: /app1, pathType: Prefix, backend.service: {name: app1, port: {number: 80}}
#   - path: /app2, pathType: Prefix, backend.service: {name: app2, port: {number: 8080}}
EOF
}

# --- A13 --------------------------------------------------------------------
addk ka13 storage 300 "StorageClass, Pending PVC and its event message" \
  "StorageClass + PVC YAML from the docs; k -n moon describe pvc moon-pvc (Events) or k get events --field-selector involvedObject.name=moon-pvc"
setup_ka13() {
  kfresh ka13; ensure_ns moon
  kdel moon pvc/moon-pvc
  kubectl delete storageclass moon-retain --ignore-not-found >/dev/null 2>&1
}
q_ka13() { cat <<EOF
Team Moon needs storage.
  1. Create a StorageClass named moon-retain with provisioner moon-retainer
     and reclaimPolicy Retain.
  2. In Namespace moon create a PersistentVolumeClaim named moon-pvc that
     requests 3Gi with access mode ReadWriteOnce and uses moon-retain.
  3. The claim will stay Pending because nothing provisions for
     moon-retainer. Write the event message that tells why to
       $(kdir ka13)/pvc-reason
EOF
}
v_ka13() {
  expect_exists_cluster storageclass/moon-retain || return
  expect_eq "provisioner" "$(jpc storageclass/moon-retain '{.provisioner}')" "moon-retainer"
  expect_eq "reclaimPolicy" "$(jpc storageclass/moon-retain '{.reclaimPolicy}')" "Retain"
  expect_exists moon pvc/moon-pvc || return
  expect_eq "PVC storageClassName" "$(jp moon pvc/moon-pvc '{.spec.storageClassName}')" "moon-retain"
  expect_eq "PVC request" "$(jp moon pvc/moon-pvc '{.spec.resources.requests.storage}')" "3Gi"
  expect_has "PVC accessModes" "$(jp moon pvc/moon-pvc '{.spec.accessModes[*]}')" "ReadWriteOnce"
  expect_eq "PVC phase" "$(jp moon pvc/moon-pvc '{.status.phase}')" "Pending"
  expect_file "$(kdir ka13)/pvc-reason" "waiting for a volume to be created"
}
s_ka13() { cat <<EOF
cat <<'YAML' | k apply -f -
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: moon-retain
provisioner: moon-retainer
reclaimPolicy: Retain
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: moon-pvc
  namespace: moon
spec:
  storageClassName: moon-retain
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 3Gi
YAML
k -n moon describe pvc moon-pvc        # Events: ... waiting for a volume to be created ...
k -n moon get events --field-selector involvedObject.name=moon-pvc \\
  -o jsonpath='{.items[0].message}' > $(kdir ka13)/pvc-reason
EOF
}

# --- A14 --------------------------------------------------------------------
addk ka14 services 180 "ClusterIP Service to NodePort 30100" \
  "k -n jupiter edit svc jupiter-crew-svc: type NodePort and nodePort: 30100 in the port entry"
setup_ka14() {
  reset_ns jupiter
  kubectl -n jupiter apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: jupiter-crew-deploy
spec:
  replicas: 1
  selector:
    matchLabels: {id: jupiter-crew}
  template:
    metadata:
      labels: {id: jupiter-crew}
    spec:
      containers:
      - name: jupiter-crew
        image: $IMG_BUSYBOX
        command: ["sh", "-c", "mkdir -p /www && echo jupiter crew > /www/index.html && exec httpd -f -p 80 -h /www"]
---
apiVersion: v1
kind: Service
metadata:
  name: jupiter-crew-svc
spec:
  type: ClusterIP
  selector: {id: jupiter-crew}
  ports:
  - name: http
    port: 8080
    targetPort: 80
YAML
}
q_ka14() { cat <<EOF
In Namespace jupiter you'll find a Deployment with a ClusterIP Service
named jupiter-crew-svc. Change this Service to a NodePort one so it's
reachable on port 30100 on all nodes. Test the NodePort Service using the
internal IP of a node (k get nodes -o wide).
EOF
}
v_ka14() {
  local s=svc/jupiter-crew-svc
  expect_exists jupiter $s || return
  expect_eq "type" "$(jp jupiter $s '{.spec.type}')" "NodePort"
  expect_eq "nodePort" "$(jp jupiter $s '{.spec.ports[0].nodePort}')" "30100"
  expect_eq "port (unchanged)" "$(jp jupiter $s '{.spec.ports[0].port}')" "8080"
  expect_svc_selects jupiter jupiter-crew-svc jupiter-crew-deploy
}
s_ka14() { cat <<'EOF'
k -n jupiter edit svc jupiter-crew-svc
spec:
  type: NodePort
  ports:
  - name: http
    port: 8080
    targetPort: 80
    nodePort: 30100
# or: k -n jupiter patch svc jupiter-crew-svc -p '{"spec":{"type":"NodePort","ports":[{"port":8080,"nodePort":30100}]}}'
k get nodes -o wide                       # INTERNAL-IP
k run tmp --rm -i --restart=Never --image=busybox:1 -- wget -qO- <INTERNAL-IP>:30100
EOF
}

# --- A15 --------------------------------------------------------------------
addk ka15 config 240 "Missing ConfigMap blocks a Deployment" \
  "k -n moon describe pod (FailedMount: configmap not found); k -n moon create cm configmap-web-moon-html --from-file=index.html=FILE"
setup_ka15() {
  local marker="web-moon-$RANDOM$RANDOM"
  kfresh ka15; ensure_ns moon; kset ka15 marker "$marker"
  kdel moon deploy/web-moon cm/configmap-web-moon-html
  cat > "$(kdir ka15)/web-moon.html" <<HTML
<html>
<head><title>Web Moon Webpage</title></head>
<body>This is some great content. ($marker)</body>
</html>
HTML
  kubectl -n moon apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-moon
spec:
  replicas: 2
  selector:
    matchLabels: {app: web-moon}
  template:
    metadata:
      labels: {app: web-moon}
    spec:
      volumes:
      - name: html-volume
        configMap:
          name: configmap-web-moon-html
      containers:
      - name: nginx
        image: $KIMG_NGINX_OLD
        volumeMounts:
        - name: html-volume
          mountPath: /usr/share/nginx/html
YAML
}
q_ka15() { cat <<EOF
Team Moon has a webserver Deployment web-moon in Namespace moon. Its Pods
are stuck in ContainerCreating because a ConfigMap is missing.
Create ConfigMap configmap-web-moon-html with the content of
    $(kdir ka15)/web-moon.html
under the key index.html. The Pods should then run.
Test the nginx configuration, for example with curl from a temporary Pod.
EOF
}
v_ka15() {
  local marker pod
  marker="$(kget ka15 marker)"
  expect_exists moon cm/configmap-web-moon-html || return
  expect_has "ConfigMap key index.html" "$(jp moon cm/configmap-web-moon-html '{.data.index\.html}')" "$marker"   # ckx: ConfigMap key index.html holds the original page
  expect_ready moon deploy/web-moon
  pod="$(first_pod moon app=web-moon)"
  if [[ -n "$pod" ]]; then
    expect_has "page served by $pod" "$(kubectl -n moon exec "$pod" -- cat /usr/share/nginx/html/index.html 2>/dev/null)" "$marker"
  fi
}
s_ka15() { cat <<EOF
k -n moon get pod                      # ContainerCreating
k -n moon describe pod <web-moon-...>  # MountVolume.SetUp failed: configmap "configmap-web-moon-html" not found
k -n moon create cm configmap-web-moon-html --from-file=index.html=$(kdir ka15)/web-moon.html
k -n moon rollout restart deploy web-moon     # optional: no waiting for the mount retry
k -n moon get pod -o wide
k run tmp --rm -i --restart=Never --image=busybox:1 -- wget -qO- <POD-IP>
EOF
}

# --- A16 --------------------------------------------------------------------
addk ka16 deployments 240 "imagePullPolicy for app and native sidecar, grace period" \
  "k -n titan edit deploy harvester: imagePullPolicy on containers[] and initContainers[], spec.template.spec.terminationGracePeriodSeconds"
setup_ka16() {
  ensure_ns titan; kdel titan deploy/harvester
  kubectl -n titan apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: harvester
spec:
  replicas: 1
  selector:
    matchLabels: {app: harvester}
  template:
    metadata:
      labels: {app: harvester}
    spec:
      initContainers:
      - name: harvester-sidecar
        image: $IMG_BUSYBOX
        imagePullPolicy: Always
        restartPolicy: Always
        command: ["sh", "-c", "while true; do echo collecting; sleep 10; done"]
      containers:
      - name: harvester
        image: $IMG_BUSYBOX
        imagePullPolicy: Always
        command: ["sleep", "1d"]
YAML
}
q_ka16() { cat <<EOF
In Namespace titan, Deployment harvester runs the application container
harvester and a native sidecar container harvester-sidecar (an
initContainer with restartPolicy: Always).
  1. container harvester:          imagePullPolicy IfNotPresent
  2. sidecar harvester-sidecar:    imagePullPolicy Never
  3. the Pods should get 60 seconds to shut down gracefully
EOF
}
v_ka16() {
  local d=deploy/harvester
  expect_exists titan $d || return
  expect_eq "harvester imagePullPolicy" "$(cjpd titan $d harvester '.imagePullPolicy')" "IfNotPresent"
  expect_eq "sidecar imagePullPolicy" "$(jp titan $d '{.spec.template.spec.initContainers[?(@.name=="harvester-sidecar")].imagePullPolicy}')" "Never"
  expect_eq "sidecar restartPolicy (still a sidecar)" "$(jp titan $d '{.spec.template.spec.initContainers[?(@.name=="harvester-sidecar")].restartPolicy}')" "Always"
  expect_eq "terminationGracePeriodSeconds" "$(jp titan $d '{.spec.template.spec.terminationGracePeriodSeconds}')" "60"
  expect_ready titan $d
}
s_ka16() { cat <<'EOF'
k -n titan edit deploy harvester
    spec:
      terminationGracePeriodSeconds: 60
      initContainers:
      - name: harvester-sidecar
        imagePullPolicy: Never
        restartPolicy: Always
        ...
      containers:
      - name: harvester
        imagePullPolicy: IfNotPresent
        ...
k -n titan rollout status deploy harvester
EOF
}

# --- A17 --------------------------------------------------------------------
addk ka17 multi-container 300 "InitContainer writes the web content" \
  "Add spec.template.spec.initContainers: name init-con, image busybox:1, same volumeMount, command echo 'check this out!' > MOUNT/index.html"
setup_ka17() {
  kfresh ka17; reset_ns mars
  cat > "$(kdir ka17)/test-init-container.yaml" <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: test-init-container
  namespace: mars
spec:
  replicas: 1
  selector:
    matchLabels:
      id: test-init-container
  template:
    metadata:
      labels:
        id: test-init-container
    spec:
      volumes:
      - name: content-empty
        emptyDir: {}
      containers:
      - name: nginx
        image: $KIMG_NGINX_OLD
        volumeMounts:
        - name: content-empty
          mountPath: /usr/share/nginx/html
        ports:
        - containerPort: 80
YAML
}
q_ka17() { cat <<EOF
Last lunch you told your coworker from department Mars Inc how amazing
InitContainers are. Now he would like to see one in action.
There is a Deployment yaml at
    $(kdir ka17)/test-init-container.yaml
It spins up a single nginx Pod that serves files from a mounted volume,
which is empty right now.
Create an InitContainer named init-con, image busybox:1, which also mounts
that volume and creates a file index.html with the content
    check this out!
in the root of the mounted volume. Create the Deployment from the file and
test it, for example with curl from a temporary Pod.
EOF
}
v_ka17() {
  local d=deploy/test-init-container pod
  expect_file "$(kdir ka17)/test-init-container.yaml" "name: init-con"
  expect_exists mars $d || return
  expect_has "initContainer image" "$(jp mars $d '{.spec.template.spec.initContainers[?(@.name=="init-con")].image}')" "busybox"
  expect_has "init-con mounts the volume" "$(jp mars $d '{.spec.template.spec.initContainers[?(@.name=="init-con")].volumeMounts[*].name}')" "content-empty"
  expect_ready mars $d
  pod="$(first_pod mars id=test-init-container)"
  [[ -n "$pod" ]] && expect_eq "index.html served by nginx" \
    "$(kubectl -n mars exec "$pod" -c nginx -- cat /usr/share/nginx/html/index.html 2>/dev/null | tr -d '\r\n')" "check this out!"
}
s_ka17() { cat <<EOF
vi $(kdir ka17)/test-init-container.yaml      # in spec.template.spec:
      initContainers:
      - name: init-con
        image: busybox:1
        command: ["sh", "-c", "echo 'check this out!' > /tmp/web-content/index.html"]
        volumeMounts:
        - name: content-empty
          mountPath: /tmp/web-content
k apply -f $(kdir ka17)/test-init-container.yaml
k -n mars get pod -o wide
k run tmp --rm -i --restart=Never --image=busybox:1 -- wget -qO- <POD-IP>
EOF
}

# --- B1 ---------------------------------------------------------------------
addk kb01 config 180 "Count and delete ConfigMaps by label" \
  "k -n pine-project-1 get cm -l purpose=cache --no-headers | wc -l > FILE; k -n pine-project-2 delete cm -l purpose=expired"
setup_kb01() {
  local i docs=""
  kfresh kb01; reset_ns pine-project-1; reset_ns pine-project-2
  for ((i = 1; i <= 14; i++)); do docs+="---
apiVersion: v1
kind: ConfigMap
metadata: {name: cache-$i, namespace: pine-project-1, labels: {purpose: cache}}
data: {slot: \"$i\"}
"; done
  for i in session-1 session-2 session-3 data-1 data-2 data-3; do docs+="---
apiVersion: v1
kind: ConfigMap
metadata: {name: $i, namespace: pine-project-1, labels: {purpose: ${i%-*}}}
data: {slot: \"$i\"}
"; done
  for i in 1 2 3 4 5; do docs+="---
apiVersion: v1
kind: ConfigMap
metadata: {name: old-settings-$i, namespace: pine-project-2, labels: {purpose: expired}}
data: {slot: \"$i\"}
"; done
  for i in 1 2 3 4; do docs+="---
apiVersion: v1
kind: ConfigMap
metadata: {name: settings-$i, namespace: pine-project-2, labels: {purpose: active}}
data: {slot: \"$i\"}
"; done
  printf '%s' "$docs" | kubectl apply -f - >/dev/null 2>&1
}
q_kb01() { cat <<EOF
  1. In Namespace pine-project-1 count the ConfigMaps that have the label
     purpose=cache and write only the number to
       $(kdir kb01)/cache-count
  2. In Namespace pine-project-2 delete all ConfigMaps with the label
     purpose=expired. Leave every other ConfigMap in place.
EOF
}
v_kb01() {
  local n
  expect_eq "cache-count" "$(fileval "$(kdir kb01)/cache-count")" "14"
  n="$(kubectl -n pine-project-2 get cm -l purpose=expired --no-headers 2>/dev/null | wc -l | tr -d ' ')"
  expect_eq "purpose=expired ConfigMaps left" "$n" "0"
  n="$(kubectl -n pine-project-2 get cm -l 'purpose,purpose!=expired' --no-headers 2>/dev/null | wc -l | tr -d ' ')"
  expect_eq "other ConfigMaps in pine-project-2 kept" "$n" "4"
  n="$(kubectl -n pine-project-1 get cm -l purpose --no-headers 2>/dev/null | wc -l | tr -d ' ')"
  expect_eq "ConfigMaps in pine-project-1 untouched" "$n" "20"
}
s_kb01() { cat <<EOF
k -n pine-project-1 get cm -l purpose=cache --no-headers | wc -l > $(kdir kb01)/cache-count
k -n pine-project-2 get cm --show-labels
k -n pine-project-2 delete cm -l purpose=expired
EOF
}

# --- B2 ---------------------------------------------------------------------
addk kb02 pods 180 "Pod plus a script that prints its status" \
  'k run pod1 --image=httpd:alpine $do > pod1.yaml (rename the container); echo "kubectl get pod pod1 -o jsonpath={.status.phase}" > FILE'
setup_kb02() { kfresh kb02; kdel default pod/pod1; }
q_kb02() { cat <<EOF
Create a single Pod named pod1 in Namespace default, image httpd:alpine,
container name pod1-container.
Your manager would like to run a command manually on occasion to output
the status of that exact Pod. Write a command that does this into
    $(kdir kb02)/pod1-status-command.sh
The command should use kubectl.
EOF
}
v_kb02() {
  local f out; f="$(kdir kb02)/pod1-status-command.sh"
  expect_exists default pod/pod1 || return
  expect_eq "container name" "$(jp default pod/pod1 "{$PC.name}")" "pod1-container"
  expect_eq "image" "$(jp default pod/pod1 "{$PC.image}")" "httpd:alpine"
  expect_running default pod/pod1
  expect_file "$f" "kubectl" || return
  if command -v timeout >/dev/null 2>&1; then out="$(timeout 20 bash "$f" 2>/dev/null)"; else out="$(bash "$f" 2>/dev/null)"; fi
  expect_has "output of the script" "$(norm "$out")" "Running"
}
s_kb02() { cat <<EOF
k run pod1 --image=httpd:alpine \$do > pod1.yaml
vi pod1.yaml                 # containers[0].name: pod1-container
k apply -f pod1.yaml
echo 'kubectl -n default get pod pod1 -o jsonpath="{.status.phase}"' > $(kdir kb02)/pod1-status-command.sh
bash $(kdir kb02)/pod1-status-command.sh       # Running
EOF
}

# --- B3 ---------------------------------------------------------------------
addk kb03 labels 180 "Label and annotate Pods by selector" \
  "k -n oak label pod -l type=worker protected=true (same for runner); k -n oak annotate pod -l protected=true protected=\"do not delete this pod\""
setup_kb03() {
  local t i docs=""
  reset_ns oak
  for t in worker runner test messenger; do
    for i in 1 2 3; do docs+="---
apiVersion: v1
kind: Pod
metadata: {name: oak-$t-$i, labels: {type: $t, id: oak-$t-$i}}
spec:
  containers:
  - name: c
    image: $IMG_BUSYBOX
    command: [\"sleep\", \"1d\"]
"; done
  done
  printf '%s' "$docs" | kubectl -n oak apply -f - >/dev/null 2>&1
}
q_kb03() { cat <<EOF
Team Oak needs some housekeeping in Namespace oak.
  1. Add the label protected=true to all Pods with the label type=worker or
     type=runner.
  2. Then add the annotation  protected="do not delete this pod"  to all
     Pods that have the label protected=true.
EOF
}
v_kb03() {
  local name type prot ann rest want=0 good=0 wrong=0
  while IFS='|' read -r name type prot ann rest; do
    [[ -z "$name" ]] && continue
    [[ "$prot" == "<no value>" ]] && prot=""
    [[ "$ann" == "<no value>" ]] && ann=""
    if [[ "$type" == worker || "$type" == runner ]]; then
      want=$((want + 1))
      [[ "$prot" == true && "$ann" == "do not delete this pod" ]] && good=$((good + 1))
    elif [[ -n "$prot" ]]; then
      wrong=$((wrong + 1))
    fi
  done < <(kubectl -n oak get pods -o go-template='{{range .items}}{{.metadata.name}}|{{index .metadata.labels "type"}}|{{index .metadata.labels "protected"}}|{{with .metadata.annotations}}{{index . "protected"}}{{end}}|{{"\n"}}{{end}}' 2>/dev/null)
  if (( want > 0 && good == want )); then ok "all $want worker/runner Pods labelled and annotated"
  else bad "$good of $want worker/runner Pods have protected=true AND the annotation"; fi
  if (( wrong == 0 )); then ok "no other Pod got the protected label"; else bad "$wrong Pods of other types got the protected label"; fi
}
s_kb03() { cat <<'EOF'
k -n oak get pod --show-labels
k -n oak label pod -l type=worker protected=true
k -n oak label pod -l type=runner protected=true
#   one command: k -n oak label pod -l 'type in (worker,runner)' protected=true
k -n oak annotate pod -l protected=true protected="do not delete this pod"
EOF
}

# --- B4 ---------------------------------------------------------------------
addk kb04 helm 420 "Helm: uninstall, upgrade, install with values, remove a stuck release" \
  "helm -n birch ls -a; helm uninstall; helm upgrade REL CHART; helm install REL CHART --set replicaCount=2; the stuck one shows STATUS pending-install"
kb04_chart() {   # dir name
  mkdir -p "$1/templates"
  cat > "$1/Chart.yaml" <<EOF
apiVersion: v2
name: $2
description: Team Birch $2 chart
type: application
version: 0.1.0
appVersion: "1.0"
EOF
  cat > "$1/values.yaml" <<EOF
replicaCount: 1
image: $IMG_BUSYBOX
EOF
  cat > "$1/templates/deployment.yaml" <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ .Release.Name }}
  labels:
    app: {{ .Release.Name }}
spec:
  replicas: {{ .Values.replicaCount }}
  selector:
    matchLabels:
      app: {{ .Release.Name }}
  template:
    metadata:
      labels:
        app: {{ .Release.Name }}
    spec:
      containers:
      - name: {{ .Chart.Name }}
        image: {{ .Values.image }}
        command: ["sh", "-c", "mkdir -p /www && echo {{ .Chart.Name }}-{{ .Chart.Version }} > /www/index.html && exec httpd -f -p 80 -h /www"]
EOF
}
kb04_make_pending() {   # release — rewrite its Helm record so it shows as pending-install
  local sec data
  sec="$(kubectl -n birch get secret -l "owner=helm,name=$1" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)"
  [[ -n "$sec" ]] || return 1
  data="$(kubectl -n birch get secret "$sec" -o jsonpath='{.data.release}' | base64 -d | base64 -d | gzip -dc \
          | sed 's/"status":"deployed"/"status":"pending-install"/' | gzip -c | base64 | tr -d '\n' | base64 | tr -d '\n')"
  [[ -n "$data" ]] || return 1
  kubectl -n birch patch secret "$sec" --type merge -p "{\"data\":{\"release\":\"$data\"}}" >/dev/null 2>&1 \
    && kubectl -n birch label secret "$sec" status=pending-install --overwrite >/dev/null 2>&1
}
kb04_release() {   # release — its JSON object from 'helm list -a -o json'
  helm -n birch list -a -o json 2>/dev/null | grep -o "{\"name\":\"$1\"[^}]*}"
}
kb04_field() { sed -n "s/.*\"$1\":\"\\([^\"]*\\)\".*/\\1/p"; }
setup_kb04() {
  local d r; d="$(kdir kb04)"
  kfresh kb04; reset_ns birch
  command -v helm >/dev/null 2>&1 || return 0
  mkdir -p "$d/charts" "$d/src"
  kb04_chart "$d/src/apiv" apiv; kb04_chart "$d/src/apache" apache
  helm package "$d/src/apiv" --version 1.0.0 -d "$d/charts" >/dev/null 2>&1
  helm package "$d/src/apiv" --version 1.1.0 -d "$d/charts" >/dev/null 2>&1
  helm package "$d/src/apache" --version 1.0.0 -d "$d/charts" >/dev/null 2>&1
  rm -rf "$d/src"
  for r in apiv1 apiv2 daniel; do
    helm -n birch install "internal-issue-report-$r" "$d/charts/apiv-1.0.0.tgz" >/dev/null 2>&1
  done
  kb04_make_pending internal-issue-report-daniel
}
q_kb04() {
  local h="found"; command -v helm >/dev/null 2>&1 || h="NOT found — install helm, then type reset"
  [[ -n "${CKX_LAB:-}" ]] || echo "(Needs the helm CLI on this machine: $h)"
  cat <<EOF
Team Birch manages its Helm releases in Namespace birch. Please:
  1. Delete release internal-issue-report-apiv1
  2. Upgrade release internal-issue-report-apiv2 to the newer chart version
       $(kdir kb04)/charts/apiv-1.1.0.tgz
  3. Install a new release internal-issue-report-apache from the chart
       $(kdir kb04)/charts/apache-1.0.0.tgz
     The Deployment should have 2 replicas, set via Helm values.
  4. There seems to be a broken release, stuck in pending-install state.
     Find it and delete it.
(The simulator installs from its chart repo killer-sh; here the charts are
 local .tgz files — the helm commands are otherwise the same.)
EOF
}
v_kb04() {
  local o
  command -v helm >/dev/null 2>&1 || { bad "helm not found — install it, then type reset"; return; }   # ckx: helm CLI available
  if [[ -z "$(kb04_release internal-issue-report-apiv1)" ]]; then ok "internal-issue-report-apiv1 deleted"; else bad "internal-issue-report-apiv1 still exists"; fi
  o="$(kb04_release internal-issue-report-apiv2)"
  if [[ -n "$o" ]]; then   # ckx: release internal-issue-report-apiv2 upgraded to apiv-1.1.0
    expect_eq "apiv2 chart" "$(kb04_field chart <<< "$o")" "apiv-1.1.0"
    expect_eq "apiv2 status" "$(kb04_field status <<< "$o")" "deployed"
  else bad "release internal-issue-report-apiv2 is gone — it should be upgraded, not deleted"; fi
  o="$(kb04_release internal-issue-report-apache)"
  if [[ -n "$o" ]]; then   # ckx: release internal-issue-report-apache installed with 2 replicas
    expect_eq "apache chart" "$(kb04_field chart <<< "$o")" "apache-1.0.0"
    expect_has "apache values" "$(helm -n birch get values internal-issue-report-apache 2>/dev/null)" "replicaCount: 2"
    expect_eq "apache Deployment replicas" "$(jp birch deploy/internal-issue-report-apache '{.spec.replicas}')" "2"
  else bad "release internal-issue-report-apache not installed"; fi
  if [[ -z "$(kb04_release internal-issue-report-daniel)" ]]; then ok "stuck release internal-issue-report-daniel deleted"
  else bad "a release is still pending-install (helm -n birch ls -a)"; fi
}
s_kb04() { cat <<EOF
helm -n birch ls -a
helm -n birch uninstall internal-issue-report-apiv1
helm -n birch upgrade internal-issue-report-apiv2 $(kdir kb04)/charts/apiv-1.1.0.tgz
helm show values $(kdir kb04)/charts/apache-1.0.0.tgz          # -> replicaCount
helm -n birch install internal-issue-report-apache $(kdir kb04)/charts/apache-1.0.0.tgz --set replicaCount=2
helm -n birch ls -a                     # STATUS pending-install
helm -n birch uninstall internal-issue-report-daniel
# simulator: helm repo update; helm -n birch upgrade internal-issue-report-apiv2 killer-sh/...
EOF
}

# --- B5 ---------------------------------------------------------------------
addk kb05 jobs 300 "CronJob with Pod and container securityContext" \
  'k -n aspen create cronjob aspen-beat --schedule="*/10 * * * *" --image=bash:5 $do -- bash -c "..." > cj.yaml; add both securityContexts'
setup_kb05() { ensure_ns aspen; kdel aspen cronjob/aspen-beat; }
q_kb05() { cat <<EOF
In Namespace aspen create a CronJob named aspen-beat that
  • runs every 10 minutes:   */10 * * * *
  • has one container named beat, image bash:5, running
        bash -c 'echo aspen heartbeat; date'
  • Pod-level securityContext:    runAsNonRoot: true, runAsUser: 1000
  • container-level securityContext:
        allowPrivilegeEscalation: false, readOnlyRootFilesystem: true
Optional: start a Job from it to see it run.
EOF
}
v_kb05() {
  local c=cronjob/aspen-beat ps='.spec.jobTemplate.spec.template.spec.securityContext'
  expect_exists aspen $c || return
  expect_eq "schedule" "$(jp aspen $c '{.spec.schedule}')" "*/10 * * * *"
  expect_eq "container name" "$(jp aspen $c "{$CC.name}")" "beat"
  expect_eq "image" "$(jp aspen $c "{$CC.image}")" "bash:5"
  expect_has "command" "$(norm "$(jp aspen $c "{$CC.command[*]} {$CC.args[*]}")")" "echo aspen heartbeat"
  expect_eq "Pod runAsNonRoot" "$(jp aspen $c "{$ps.runAsNonRoot}")" "true"
  expect_eq "Pod runAsUser" "$(jp aspen $c "{$ps.runAsUser}")" "1000"
  expect_eq "container allowPrivilegeEscalation" "$(jp aspen $c "{$CC.securityContext.allowPrivilegeEscalation}")" "false"
  expect_eq "container readOnlyRootFilesystem" "$(jp aspen $c "{$CC.securityContext.readOnlyRootFilesystem}")" "true"
}
s_kb05() { cat <<'EOF'
k -n aspen create cronjob aspen-beat --schedule="*/10 * * * *" --image=bash:5 $do \
  -- bash -c 'echo aspen heartbeat; date' > aspen-beat.yaml
vi aspen-beat.yaml           # in spec.jobTemplate.spec.template.spec:
          securityContext:
            runAsNonRoot: true
            runAsUser: 1000
          containers:
          - name: beat
            ...
            securityContext:
              allowPrivilegeEscalation: false
              readOnlyRootFilesystem: true
k apply -f aspen-beat.yaml
k -n aspen create job beat-test --from=cronjob/aspen-beat; k -n aspen logs job/beat-test
EOF
}

# --- B6 ---------------------------------------------------------------------
addk kb06 probes 180 "Pod with an exec readinessProbe" \
  'k run pod6 --image=busybox:1 $do --command -- sh -c "touch /tmp/ready && sleep 1d" > pod6.yaml; add readinessProbe.exec'
setup_kb06() { kdel default pod/pod6; }
q_kb06() { cat <<EOF
Create a single Pod named pod6 in Namespace default, image busybox:1. It
should run the command   touch /tmp/ready && sleep 1d
Add a readinessProbe that executes   cat /tmp/ready
with initialDelaySeconds 5 and periodSeconds 10.
Confirm the Pod becomes ready.
EOF
}
v_kb06() {
  local p=pod/pod6
  expect_exists default $p || return
  expect_has "image" "$(jp default $p "{$PC.image}")" "busybox"
  expect_has "command" "$(norm "$(jp default $p "{$PC.command[*]} {$PC.args[*]}")")" "touch /tmp/ready"
  expect_has "readinessProbe exec" "$(norm "$(jp default $p "{$PC.readinessProbe.exec.command[*]}")")" "cat /tmp/ready"
  expect_eq "initialDelaySeconds" "$(jp default $p "{$PC.readinessProbe.initialDelaySeconds}")" "5"
  expect_eq "periodSeconds" "$(jp default $p "{$PC.readinessProbe.periodSeconds}")" "10"
  expect_eq "Ready" "$(jp default $p '{.status.conditions[?(@.type=="Ready")].status}')" "True"
}
s_kb06() { cat <<'EOF'
k run pod6 --image=busybox:1 $do --command -- sh -c "touch /tmp/ready && sleep 1d" > pod6.yaml
vi pod6.yaml                 # under the container:
    readinessProbe:
      exec:
        command: ["sh", "-c", "cat /tmp/ready"]
      initialDelaySeconds: 5
      periodSeconds: 10
k apply -f pod6.yaml
k get pod pod6               # READY 1/1 after ~5s
EOF
}

# --- B7 ---------------------------------------------------------------------
addk kb07 deployments 300 "Fix a deprecated HPA and add a memory target" \
  "k api-resources | grep -i autoscal (-> autoscaling/v2); edit apiVersion, min/max and append a second Resource metric for memory"
setup_kb07() {
  kfresh kb07; reset_ns cherry
  kubectl -n cherry apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: cherry-app
spec:
  replicas: 1
  selector:
    matchLabels: {app: cherry-app}
  template:
    metadata:
      labels: {app: cherry-app}
    spec:
      containers:
      - name: cherry-app
        image: $IMG_BUSYBOX
        command: ["sleep", "1d"]
        resources:
          requests: {cpu: 10m, memory: 16Mi}
YAML
  cat > "$(kdir kb07)/hpa.yaml" <<'YAML'
apiVersion: autoscaling/v2beta2
kind: HorizontalPodAutoscaler
metadata:
  name: cherry-app
  namespace: cherry
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: cherry-app
  minReplicas: 1
  maxReplicas: 3
  metrics:
  - type: Resource
    resource:
      name: cpu
      target:
        type: Utilization
        averageUtilization: 50
YAML
}
q_kb07() { cat <<EOF
The file
    $(kdir kb07)/hpa.yaml
holds a HorizontalPodAutoscaler for Deployment cherry-app in Namespace
cherry, but it uses an API version this cluster no longer serves.
  1. Fix the API version
  2. Set minReplicas 2 and maxReplicas 5
  3. Keep the CPU target and add a memory target: average utilization 80
  4. Apply the file
EOF
}
v_kb07() {
  local f h=hpa/cherry-app; f="$(kdir kb07)/hpa.yaml"
  if grep -q '^apiVersion: autoscaling/v2 *$' "$f" 2>/dev/null; then ok "hpa.yaml uses autoscaling/v2"; else bad "hpa.yaml: apiVersion must be autoscaling/v2"; fi
  expect_exists cherry $h || return
  expect_eq "scaleTargetRef" "$(jp cherry $h '{.spec.scaleTargetRef.name}')" "cherry-app"
  expect_eq "minReplicas" "$(jp cherry $h '{.spec.minReplicas}')" "2"
  expect_eq "maxReplicas" "$(jp cherry $h '{.spec.maxReplicas}')" "5"
  expect_eq "cpu averageUtilization" "$(jp cherry $h '{.spec.metrics[?(@.resource.name=="cpu")].resource.target.averageUtilization}')" "50"
  expect_eq "memory averageUtilization" "$(jp cherry $h '{.spec.metrics[?(@.resource.name=="memory")].resource.target.averageUtilization}')" "80"
}
s_kb07() { cat <<EOF
k api-resources | grep -i autoscal          # autoscaling/v2
vi $(kdir kb07)/hpa.yaml
apiVersion: autoscaling/v2
...
  minReplicas: 2
  maxReplicas: 5
  metrics:
  - type: Resource
    resource:
      name: cpu
      target: {type: Utilization, averageUtilization: 50}
  - type: Resource
    resource:
      name: memory
      target: {type: Utilization, averageUtilization: 80}
k apply -f $(kdir kb07)/hpa.yaml
EOF
}

# --- B8 ---------------------------------------------------------------------
addk kb08 deployments 180 "Roll back a broken Deployment revision" \
  "k -n aspen get deploy; k -n aspen rollout history deploy NAME; k -n aspen rollout undo deploy NAME"
setup_kb08() {
  local d=deploy/aspen-api
  ensure_ns aspen; kdel aspen $d
  kubectl -n aspen apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: aspen-api
  annotations:
    kubernetes.io/change-cause: initial release $KIMG_NGINX_OLD
spec:
  replicas: 3
  strategy:
    type: Recreate
  selector:
    matchLabels: {app: aspen-api}
  template:
    metadata:
      labels: {app: aspen-api}
    spec:
      containers:
      - name: nginx
        image: $KIMG_NGINX_OLD
YAML
  wait_observed aspen $d
  kubectl -n aspen set image $d nginx="$KIMG_NGINX_NEW" >/dev/null 2>&1
  kubectl -n aspen annotate $d kubernetes.io/change-cause="update to $KIMG_NGINX_NEW" --overwrite >/dev/null 2>&1
  wait_observed aspen $d
  kubectl -n aspen set image $d nginx="nginx:1.28-alpine-hotfix" >/dev/null 2>&1
  kubectl -n aspen annotate $d kubernetes.io/change-cause="hotfix release" --overwrite >/dev/null 2>&1
  wait_observed aspen $d
}
q_kb08() { cat <<EOF
A Deployment in Namespace aspen was updated recently, but the latest
revision is broken: 0 of 3 Pods become ready.
Check the rollout history and roll the Deployment back to a revision that
works. All 3 Pods should be ready again.
EOF
}
v_kb08() {
  local d=deploy/aspen-api img
  expect_exists aspen $d || return
  img="$(cjpd aspen $d nginx '.image')"
  if [[ "$img" == "$KIMG_NGINX_OLD" || "$img" == "$KIMG_NGINX_NEW" ]]; then ok "image $img (a working revision)"
  else bad "image is $img — roll back to a working revision"; fi
  expect_ready aspen $d
}
s_kb08() { cat <<'EOF'
k -n aspen get deploy,pod              # aspen-api 0/3, ImagePullBackOff
k -n aspen rollout history deploy aspen-api
k -n aspen rollout history deploy aspen-api --revision=2     # check what a revision contains
k -n aspen rollout undo deploy aspen-api                      # back to the previous revision
k -n aspen rollout status deploy aspen-api
EOF
}

# --- B9 ---------------------------------------------------------------------
addk kb09 services 180 "Service selects no Pods: fix it" \
  "k -n pine describe svc manager-api-svc (Endpoints: <none>); compare the selector with k -n pine get pod --show-labels"
setup_kb09() {
  reset_ns pine
  kubectl -n pine apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: manager-api-deployment
spec:
  replicas: 2
  selector:
    matchLabels: {id: manager-api-pod}
  template:
    metadata:
      labels: {id: manager-api-pod}
    spec:
      containers:
      - name: manager-api
        image: $IMG_BUSYBOX
        command: ["sh", "-c", "mkdir -p /www && echo manager api > /www/index.html && exec httpd -f -p 80 -h /www"]
---
apiVersion: v1
kind: Service
metadata:
  name: manager-api-svc
spec:
  selector: {id: manager-api-deployment}
  ports:
  - port: 4444
    targetPort: 80
YAML
}
q_kb09() { cat <<EOF
In Namespace pine the ClusterIP Service manager-api-svc should make the
Pods of Deployment manager-api-deployment reachable, but requests don't
arrive. Find the misconfiguration and fix it so the Service works.
Don't change the Deployment.
EOF
}
v_kb09() {
  expect_exists pine svc/manager-api-svc || return
  expect_eq "Deployment Pod label (unchanged)" "$(tlbl pine deploy/manager-api-deployment id)" "manager-api-pod"
  expect_svc_selects pine manager-api-svc manager-api-deployment
  expect_eq "Service port (unchanged)" "$(jp pine svc/manager-api-svc '{.spec.ports[0].port}')" "4444"
}
s_kb09() { cat <<'EOF'
k -n pine describe svc manager-api-svc      # Selector: id=manager-api-deployment, Endpoints: <none>
k -n pine get pod --show-labels             # Pods have id=manager-api-pod
k -n pine edit svc manager-api-svc          # spec.selector.id: manager-api-pod
k -n pine describe svc manager-api-svc      # Endpoints now listed
k run tmp --rm -i --restart=Never --image=busybox:1 -n pine -- wget -qO- manager-api-svc:4444
EOF
}

# --- B10 --------------------------------------------------------------------
addk kb10 services 300 "Pod + ClusterIP Service 3333:80, save response and logs" \
  'k -n elm run NAME --image=IMG -l project=VALUE; k -n elm expose pod NAME --name=SVC --port=3333 --target-port=80; curl from a temporary Pod'
setup_kb10() { kfresh kb10; reset_ns elm; }
q_kb10() { cat <<EOF
Team Elm needs a new cluster-internal Service in Namespace elm.
  • Create a Pod named project-plt-6cc-api, image $KIMG_NGINX_OLD,
    identified by the label  project: plt-6cc-api
  • Create a ClusterIP Service named project-plt-6cc-svc that exposes this
    Pod with TCP port redirection 3333:80
  • Use curl (e.g. from a temporary Pod) to get the response from the
    Service and write it to  $(kdir kb10)/service_test.html
  • The Pod's logs should show the request: write them to
       $(kdir kb10)/service_test.log
EOF
}
v_kb10() {
  local s=svc/project-plt-6cc-svc
  expect_exists elm pod/project-plt-6cc-api || return
  expect_eq "Pod label project" "$(lbl elm pod/project-plt-6cc-api project)" "plt-6cc-api"
  expect_has "Pod image" "$(jp elm pod/project-plt-6cc-api "{$PC.image}")" "nginx"
  expect_exists elm $s || return
  expect_eq "Service type" "$(jp elm $s '{.spec.type}')" "ClusterIP"
  expect_eq "Service port" "$(jp elm $s '{.spec.ports[0].port}')" "3333"
  expect_eq "Service targetPort" "$(jp elm $s '{.spec.ports[0].targetPort}')" "80"
  expect_has "Service selects the Pod" " $(svc_pod_names elm project-plt-6cc-svc) " " project-plt-6cc-api "
  expect_file "$(kdir kb10)/service_test.html" "Welcome to nginx"
  expect_file "$(kdir kb10)/service_test.log" "GET /"
}
s_kb10() { cat <<EOF
k -n elm run project-plt-6cc-api --image=$KIMG_NGINX_OLD --labels="project=plt-6cc-api"
k -n elm expose pod project-plt-6cc-api --name=project-plt-6cc-svc --port=3333 --target-port=80
k -n elm run tmp --rm -i --restart=Never --image=nginx:alpine -- curl -s project-plt-6cc-svc:3333 > $(kdir kb10)/service_test.html
#   (if the html file starts with a 'pod "tmp" deleted' line, remove that line)
k -n elm logs project-plt-6cc-api > $(kdir kb10)/service_test.log
EOF
}

# --- B11 --------------------------------------------------------------------
addk kb11 config 300 "Move hard-coded env vars into an annotated ConfigMap" \
  "k -n walnut get deploy walnut-app -o yaml (read the values); k create cm --from-literal; k annotate cm; env[].valueFrom.configMapKeyRef"
setup_kb11() {
  local g="Hello from Walnut" t="production-$((RANDOM % 90 + 10))"
  reset_ns walnut; kset kb11 greeting "$g"; kset kb11 target "$t"
  kubectl -n walnut apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: walnut-app
spec:
  replicas: 1
  selector:
    matchLabels: {app: walnut-app}
  template:
    metadata:
      labels: {app: walnut-app}
    spec:
      containers:
      - name: walnut-app
        image: $IMG_BUSYBOX
        command: ["sh", "-c", "while true; do echo \"\$GREETING, \$TARGET\"; sleep 10; done"]
        env:
        - name: GREETING
          value: "$g"
        - name: TARGET
          value: "$t"
YAML
}
q_kb11() { cat <<EOF
Deployment walnut-app in Namespace walnut has its settings GREETING and
TARGET hard-coded as environment variables.
  1. Create ConfigMap walnut-config with the keys GREETING and TARGET and
     the same values the Deployment uses now
  2. Annotate the ConfigMap with  managed-by=team-walnut
  3. Change the Deployment so both variables are read from walnut-config,
     and make sure the new Pod runs
EOF
}
v_kb11() {
  local d=deploy/walnut-app k ref key val envfrom
  expect_exists walnut cm/walnut-config || return
  expect_eq "ConfigMap GREETING" "$(jp walnut cm/walnut-config '{.data.GREETING}')" "$(kget kb11 greeting)"   # ckx: ConfigMap GREETING has the original value
  expect_eq "ConfigMap TARGET" "$(jp walnut cm/walnut-config '{.data.TARGET}')" "$(kget kb11 target)"   # ckx: ConfigMap TARGET has the original value
  expect_eq "annotation managed-by" "$(gt walnut cm/walnut-config '{{with .metadata.annotations}}{{index . "managed-by"}}{{end}}')" "team-walnut"
  envfrom="$(jp walnut $d "{$DC.envFrom[*].configMapRef.name}")"
  for k in GREETING TARGET; do
    ref="$(jp walnut $d "{$DC.env[?(@.name==\"$k\")].valueFrom.configMapKeyRef.name}")"
    key="$(jp walnut $d "{$DC.env[?(@.name==\"$k\")].valueFrom.configMapKeyRef.key}")"
    val="$(jp walnut $d "{$DC.env[?(@.name==\"$k\")].value}")"
    if [[ "$ref" == walnut-config && "$key" == "$k" ]]; then ok "$k from ConfigMap walnut-config"
    elif [[ " $envfrom " == *" walnut-config "* && -z "$val" && -z "$ref" ]]; then ok "$k from envFrom walnut-config"
    else bad "$k is not read from walnut-config (value: '${val:-}')"; fi
  done
  expect_ready walnut $d
}
s_kb11() { cat <<'EOF'
k -n walnut get deploy walnut-app -o yaml | grep -A1 -E 'GREETING|TARGET'
k -n walnut create cm walnut-config --from-literal=GREETING="<value>" --from-literal=TARGET="<value>"
k -n walnut annotate cm walnut-config managed-by=team-walnut
k -n walnut edit deploy walnut-app
        env:
        - name: GREETING
          valueFrom:
            configMapKeyRef: {name: walnut-config, key: GREETING}
        - name: TARGET
          valueFrom:
            configMapKeyRef: {name: walnut-config, key: TARGET}
k -n walnut logs deploy/walnut-app
EOF
}

# --- B12 --------------------------------------------------------------------
addk kb12 storage 360 "PV, PVC bound to it, Deployment mounting the claim" \
  'PV + PVC YAML from the docs. This cluster has a default StorageClass: "no storageClassName" means storageClassName: "" on both'
setup_kb12() {
  reset_ns maple
  kubectl delete pv maple-pv --ignore-not-found --wait=true --timeout=30s >/dev/null 2>&1
}
q_kb12() { cat <<EOF
  1. Create a PersistentVolume named maple-pv: 2Gi, access mode
     ReadWriteOnce, hostPath /Volumes/Data, no storageClassName.
  2. In Namespace maple create a PersistentVolumeClaim maple-pvc: 2Gi,
     ReadWriteOnce, no storageClassName. It should bind to maple-pv.
  3. In Namespace maple create a Deployment maple-deploy, image
     httpd:2-alpine, that mounts the claim at /tmp/project-data.
(Unlike the simulator, this cluster has a default StorageClass. The node
 may not have /Volumes/Data: hostPath type DirectoryOrCreate is fine.)
EOF
}
v_kb12() {
  expect_exists_cluster pv/maple-pv || return
  expect_eq "PV capacity" "$(jpc pv/maple-pv '{.spec.capacity.storage}')" "2Gi"
  expect_has "PV accessModes" "$(jpc pv/maple-pv '{.spec.accessModes[*]}')" "ReadWriteOnce"
  expect_eq "PV hostPath" "$(jpc pv/maple-pv '{.spec.hostPath.path}')" "/Volumes/Data"
  expect_eq "PV storageClassName (none)" "$(jpc pv/maple-pv '{.spec.storageClassName}')" ""
  expect_exists maple pvc/maple-pvc || return
  expect_eq "PVC storageClassName (none)" "$(jp maple pvc/maple-pvc '{.spec.storageClassName}')" ""
  expect_eq "PVC request" "$(jp maple pvc/maple-pvc '{.spec.resources.requests.storage}')" "2Gi"
  expect_eq "PVC bound to" "$(jp maple pvc/maple-pvc '{.spec.volumeName}')" "maple-pv"
  expect_eq "PVC phase" "$(jp maple pvc/maple-pvc '{.status.phase}')" "Bound"
  expect_exists maple deploy/maple-deploy || return
  expect_has "Deployment uses the claim" "$(jp maple deploy/maple-deploy '{.spec.template.spec.volumes[*].persistentVolumeClaim.claimName}')" "maple-pvc"
  expect_has "mountPath" "$(jp maple deploy/maple-deploy '{.spec.template.spec.containers[*].volumeMounts[*].mountPath}')" "/tmp/project-data"
  expect_ready maple deploy/maple-deploy
}
s_kb12() { cat <<'EOF'
cat <<'YAML' | k apply -f -
apiVersion: v1
kind: PersistentVolume
metadata:
  name: maple-pv
spec:
  storageClassName: ""
  capacity:
    storage: 2Gi
  accessModes: [ReadWriteOnce]
  hostPath:
    path: /Volumes/Data
    type: DirectoryOrCreate
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: maple-pvc
  namespace: maple
spec:
  storageClassName: ""
  volumeName: maple-pv
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 2Gi
YAML
k -n maple create deploy maple-deploy --image=httpd:2-alpine $do > maple-deploy.yaml
vi maple-deploy.yaml         # in spec.template.spec:
      volumes:
      - name: data
        persistentVolumeClaim:
          claimName: maple-pvc
      containers:
      - ...
        volumeMounts:
        - name: data
          mountPath: /tmp/project-data
k apply -f maple-deploy.yaml
EOF
}

# --- B13 --------------------------------------------------------------------
addk kb13 networking 300 "Egress NetworkPolicy: only to api Pods and DNS" \
  "podSelector id=frontend, policyTypes [Egress], two egress rules: to podSelector id=api, and ports 53 UDP+TCP (a rule of its own, no 'to')"
setup_kb13() {
  reset_ns cedar
  kubectl -n cedar apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: frontend
spec:
  replicas: 1
  selector:
    matchLabels: {id: frontend}
  template:
    metadata:
      labels: {id: frontend}
    spec:
      containers:
      - name: frontend
        image: $IMG_BUSYBOX
        command: ["sleep", "1d"]
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
spec:
  replicas: 1
  selector:
    matchLabels: {id: api}
  template:
    metadata:
      labels: {id: api}
    spec:
      containers:
      - name: api
        image: $IMG_BUSYBOX
        command: ["sh", "-c", "mkdir -p /www && echo api > /www/index.html && exec httpd -f -p 80 -h /www"]
---
apiVersion: v1
kind: Service
metadata:
  name: api
spec:
  selector: {id: api}
  ports:
  - port: 80
YAML
}
q_kb13() { cat <<EOF
In Namespace cedar there are Pods with the label id=frontend and Pods with
the label id=api (behind Service api).
Create a NetworkPolicy named np1 that restricts the OUTGOING traffic of the
frontend Pods. They may only connect to
  • Pods with the label id=api
  • DNS: port 53, both UDP and TCP
Everything else, e.g. external sites, should time out.
Test it from a frontend Pod: wget -qO- -T 3 http://api  (works) and
wget -qO- -T 3 http://example.com  (times out — if your cluster's network
plugin enforces NetworkPolicies).
EOF
}
v_kb13() {
  local n=netpol/np1 idx ids ports to api_ok=0 dns=""
  expect_exists cedar $n || return
  expect_eq "podSelector id" "$(jp cedar $n '{.spec.podSelector.matchLabels.id}')" "frontend"
  expect_eq "policyTypes" "$(jp cedar $n '{.spec.policyTypes[*]}')" "Egress"
  while IFS='|' read -r idx ids ports to; do
    [[ -z "$idx" ]] && continue
    ports="${ports//<no value>/TCP}"        # a port without protocol is TCP
    [[ "$ids" == *api* ]] && api_ok=1
    if [[ "$ports" == *"/53,"* ]]; then
      if [[ "$to" == to ]]; then dns="restricted"
      elif [[ "$ports" == *"UDP/53,"* && ( "$ports" == *"TCP/53,"* || "$ports" == *",/53,"* || "$ports" == "/53,"* ) ]]; then dns="${dns:-ok}"
      else dns="${dns:-partial}"; fi
    fi
  done < <(gt cedar $n '{{range $i, $r := .spec.egress}}{{$i}}|{{range $r.to}}{{with .podSelector}}{{with .matchLabels}}{{index . "id"}}{{end}}{{end}},{{end}}|,{{range $r.ports}}{{.protocol}}/{{.port}},{{end}}|{{if $r.to}}to{{else}}none{{end}}{{"\n"}}{{end}}')
  if (( api_ok )); then ok "egress allowed to Pods with id=api"; else bad "no egress rule to podSelector id=api"; fi
  case "$dns" in
    ok) ok "DNS port 53 UDP+TCP allowed (to any destination)" ;;
    restricted) bad "the port 53 rule also has a 'to' — DNS would only reach api Pods; make it a rule of its own" ;;
    partial) bad "DNS needs port 53 for both UDP and TCP" ;;
    *) bad "no egress rule for DNS port 53" ;;
  esac
}
s_kb13() { cat <<'EOF'
cat <<'YAML' | k apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: np1
  namespace: cedar
spec:
  podSelector:
    matchLabels:
      id: frontend
  policyTypes:
  - Egress
  egress:
  - to:                      # rule 1: the api Pods
    - podSelector:
        matchLabels:
          id: api
  - ports:                   # rule 2: DNS to anywhere (no 'to')
    - port: 53
      protocol: UDP
    - port: 53
      protocol: TCP
YAML
k -n cedar exec deploy/frontend -- wget -qO- -T 3 http://api          # works
k -n cedar exec deploy/frontend -- wget -qO- -T 3 http://example.com  # times out
EOF
}

# --- B14 --------------------------------------------------------------------
addk kb14 config 360 "Secrets as env vars and as a volume" \
  "k create secret generic secret1 --from-literal; k apply -f secret2.yaml; copy the Pod YAML, add env[].valueFrom.secretKeyRef + a secret volume; k replace --force -f NEW"
setup_kb14() {
  local d; d="$(kdir kb14)"
  kfresh kb14; reset_ns willow
  cat > "$d/secret-handler.yaml" <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: secret-handler
  namespace: willow
  labels:
    id: secret-handler
spec:
  volumes:
  - name: cache-volume1
    emptyDir: {}
  containers:
  - name: secret-handler
    image: $IMG_BUSYBOX
    command: ["sleep", "1d"]
    env:
    - name: SECRET_HANDLER_ID
      value: "3cf3f8f6"
    volumeMounts:
    - name: cache-volume1
      mountPath: /cache1
YAML
  cat > "$d/secret2.yaml" <<'YAML'
apiVersion: v1
kind: Secret
metadata:
  name: secret2
  namespace: willow
type: Opaque
stringData:
  app-key: willow-7f3a9c
  region: eu-central
YAML
  kubectl apply -f "$d/secret-handler.yaml" >/dev/null 2>&1
}
q_kb14() { cat <<EOF
Pod secret-handler runs in Namespace willow. Its YAML is at
    $(kdir kb14)/secret-handler.yaml
  1. Create Secret secret1 with  user=test  and  pass=pwd . Its content
     should be available in Pod secret-handler as the environment
     variables SECRET1_USER and SECRET1_PASS.
  2. There is YAML for another Secret at  $(kdir kb14)/secret2.yaml .
     Create this Secret and mount it inside the same Pod at /tmp/secret2.
  3. Save your changed Pod YAML as
       $(kdir kb14)/secret-handler-new.yaml
     and recreate the Pod from it. Keep the Pod's existing settings.
EOF
}
v_kb14() {
  local p=pod/secret-handler
  expect_exists willow secret/secret1 || return
  expect_eq "secret1 user" "$(jp willow secret/secret1 '{.data.user}' | base64 -d 2>/dev/null)" "test"
  expect_eq "secret1 pass" "$(jp willow secret/secret1 '{.data.pass}' | base64 -d 2>/dev/null)" "pwd"
  expect_exists willow secret/secret2 || return
  expect_exists willow $p || return
  expect_eq "SECRET1_USER from" "$(jp willow $p "{$PC.env[?(@.name==\"SECRET1_USER\")].valueFrom.secretKeyRef.name}/{$PC.env[?(@.name==\"SECRET1_USER\")].valueFrom.secretKeyRef.key}")" "secret1/user"
  expect_eq "SECRET1_PASS from" "$(jp willow $p "{$PC.env[?(@.name==\"SECRET1_PASS\")].valueFrom.secretKeyRef.name}/{$PC.env[?(@.name==\"SECRET1_PASS\")].valueFrom.secretKeyRef.key}")" "secret1/pass"
  expect_has "volume from secret2" "$(jp willow $p '{.spec.volumes[*].secret.secretName}')" "secret2"
  expect_has "mountPath" "$(jp willow $p "{$PC.volumeMounts[*].mountPath}")" "/tmp/secret2"
  expect_eq "existing env SECRET_HANDLER_ID kept" "$(jp willow $p "{$PC.env[?(@.name==\"SECRET_HANDLER_ID\")].value}")" "3cf3f8f6"
  expect_running willow $p
  expect_file "$(kdir kb14)/secret-handler-new.yaml" "SECRET1_USER"
}
s_kb14() { cat <<EOF
k -n willow create secret generic secret1 --from-literal=user=test --from-literal=pass=pwd
k apply -f $(kdir kb14)/secret2.yaml
cp $(kdir kb14)/secret-handler.yaml $(kdir kb14)/secret-handler-new.yaml
vi $(kdir kb14)/secret-handler-new.yaml
  volumes:
  - name: secret2-volume
    secret:
      secretName: secret2
  containers:
  - ...
    env:
    - name: SECRET1_USER
      valueFrom:
        secretKeyRef: {name: secret1, key: user}
    - name: SECRET1_PASS
      valueFrom:
        secretKeyRef: {name: secret1, key: pass}
    volumeMounts:
    - name: secret2-volume
      mountPath: /tmp/secret2
k replace --force -f $(kdir kb14)/secret-handler-new.yaml
k -n willow exec secret-handler -- env | grep SECRET1
k -n willow exec secret-handler -- ls /tmp/secret2
EOF
}

# --- B15 --------------------------------------------------------------------
addk kb15 config 360 "Scale under a ResourceQuota and LimitRange" \
  "k -n cedar-limited describe quota,limitrange; k scale; k set resources deploy reporter --requests=cpu=40m,memory=40Mi --limits=cpu=40m,memory=40Mi; k edit limitrange / quota"
setup_kb15() {
  reset_ns cedar-limited
  kubectl -n cedar-limited apply -f - >/dev/null 2>&1 <<'YAML'
apiVersion: v1
kind: LimitRange
metadata:
  name: cedar-limits
spec:
  limits:
  - type: Container
    max:
      cpu: 20m
      memory: 20Mi
---
apiVersion: v1
kind: ResourceQuota
metadata:
  name: cedar-quota
spec:
  hard:
    requests.cpu: 100m
    requests.memory: 100Mi
    limits.cpu: 100m
    limits.memory: 100Mi
YAML
  kubectl -n cedar-limited apply -f - >/dev/null 2>&1 <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: reporter
spec:
  replicas: 2
  selector:
    matchLabels: {app: reporter}
  template:
    metadata:
      labels: {app: reporter}
    spec:
      containers:
      - name: reporter
        image: $IMG_BUSYBOX
        command: ["sleep", "1d"]
        resources:
          requests: {cpu: 20m, memory: 20Mi}
          limits: {cpu: 20m, memory: 20Mi}
YAML
}
q_kb15() { cat <<EOF
Namespace cedar-limited has a LimitRange and a ResourceQuota. Deployment
reporter there needs more Pods with more resources:
  1. scale it to 4 replicas
  2. double the container's CPU and memory requests and limits
     (20m / 20Mi -> 40m / 40Mi)
  3. raise the LimitRange max to match: cpu 40m, memory 40Mi
  4. change the ResourceQuota so that exactly 5 such Pods fit:
     200m CPU and 200Mi memory, for requests and for limits
All 4 Pods must be running.
EOF
}
v_kb15() {
  local d=deploy/reporter k
  expect_exists cedar-limited $d || return
  expect_eq "replicas" "$(jp cedar-limited $d '{.spec.replicas}')" "4"
  for k in requests.cpu:40m requests.memory:40Mi limits.cpu:40m limits.memory:40Mi; do
    expect_eq "container ${k%%:*}" "$(jp cedar-limited $d "{$DC.resources.${k%%:*}}")" "${k#*:}"
  done
  expect_eq "LimitRange max cpu" "$(jp cedar-limited limitrange/cedar-limits '{.spec.limits[?(@.type=="Container")].max.cpu}')" "40m"
  expect_eq "LimitRange max memory" "$(jp cedar-limited limitrange/cedar-limits '{.spec.limits[?(@.type=="Container")].max.memory}')" "40Mi"
  local key
  for k in requests.cpu:200m requests.memory:200Mi limits.cpu:200m limits.memory:200Mi; do
    key="${k%%:*}"
    expect_eq "quota $key" "$(jp cedar-limited quota/cedar-quota "{.spec.hard.${key//./\\.}}")" "${k#*:}"
  done
  expect_ready cedar-limited $d
}
s_kb15() { cat <<'EOF'
k -n cedar-limited describe limitrange,quota
k -n cedar-limited edit limitrange cedar-limits      # max: cpu 40m, memory 40Mi
k -n cedar-limited edit quota cedar-quota            # hard: 200m / 200Mi for requests.* and limits.*
k -n cedar-limited set resources deploy reporter --requests=cpu=40m,memory=40Mi --limits=cpu=40m,memory=40Mi
k -n cedar-limited scale deploy reporter --replicas=4
k -n cedar-limited get deploy reporter          # 4/4 (if Pods were rejected earlier: k rollout restart)
EOF
}

# --- B16 --------------------------------------------------------------------
addk kb16 multi-container 300 "Native logging sidecar that tails a log file" \
  "Copy the YAML; add initContainers: name logger-con, restartPolicy: Always, the logs volumeMount, command tail -f /var/log/cleaner/cleaner.log"
setup_kb16() {
  local d; d="$(kdir kb16)"
  kfresh kb16; reset_ns fir
  cat > "$d/cleaner.yaml" <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: cleaner
  namespace: fir
spec:
  replicas: 1
  selector:
    matchLabels:
      id: cleaner
  template:
    metadata:
      labels:
        id: cleaner
    spec:
      volumes:
      - name: logs
        emptyDir: {}
      containers:
      - name: cleaner-con
        image: $IMG_BUSYBOX
        command: ["sh", "-c", "i=0; while true; do i=\$((i+1)); echo \"\$(date) cleaning run \$i: removed old files\" >> /var/log/cleaner/cleaner.log; sleep 3; done"]
        volumeMounts:
        - name: logs
          mountPath: /var/log/cleaner
YAML
  kubectl apply -f "$d/cleaner.yaml" >/dev/null 2>&1
}
q_kb16() { cat <<EOF
Deployment cleaner in Namespace fir writes its logs to
/var/log/cleaner/cleaner.log on a shared emptyDir volume named logs.
Its YAML is at  $(kdir kb16)/cleaner.yaml
  1. Copy it to  $(kdir kb16)/cleaner-new.yaml
  2. Add a native sidecar container named logger-con (an initContainer with
     restartPolicy: Always), image busybox:1, that mounts the same volume
     and writes the log file to its stdout:
       tail -f /var/log/cleaner/cleaner.log
  3. Apply the new file and check the sidecar's logs
EOF
}
v_kb16() {
  local d=deploy/cleaner ic='.spec.template.spec.initContainers[?(@.name=="logger-con")]'
  expect_file "$(kdir kb16)/cleaner-new.yaml" "logger-con"
  expect_exists fir $d || return
  expect_eq "logger-con restartPolicy" "$(jp fir $d "{$ic.restartPolicy}")" "Always"
  expect_has "logger-con image" "$(jp fir $d "{$ic.image}")" "busybox"
  expect_has "logger-con mounts" "$(jp fir $d "{$ic.volumeMounts[*].mountPath}")" "/var/log/cleaner"
  expect_has "logger-con command" "$(norm "$(jp fir $d "{$ic.command[*]} {$ic.args[*]}")")" "tail -f /var/log/cleaner/cleaner.log"
  expect_ready fir $d
  expect_has "logger-con output" "$(kubectl -n fir logs deploy/cleaner -c logger-con --tail=5 2>/dev/null)" "cleaning run"
}
s_kb16() { cat <<EOF
cp $(kdir kb16)/cleaner.yaml $(kdir kb16)/cleaner-new.yaml
vi $(kdir kb16)/cleaner-new.yaml      # in spec.template.spec:
      initContainers:
      - name: logger-con
        image: busybox:1
        restartPolicy: Always
        command: ["sh", "-c", "tail -f /var/log/cleaner/cleaner.log"]
        volumeMounts:
        - name: logs
          mountPath: /var/log/cleaner
k apply -f $(kdir kb16)/cleaner-new.yaml
k -n fir logs deploy/cleaner -c logger-con
EOF
}

# --- B17 --------------------------------------------------------------------
addk kb17 deployments 420 "Canary with Kustomize: set replica splits" \
  "t1: edit replicas in deployment-current.yaml / deployment-canary.yaml, k apply -k t1; t2: only prod/kustomization.yaml (replicas:), k apply -k t2/prod"
kb17_deploy() {   # name track replicas [namespace]
  cat <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $1
spec:
  replicas: $3
  selector:
    matchLabels: {app: web, track: $2}
  template:
    metadata:
      labels: {app: web, track: $2}
    spec:
      containers:
      - name: web
        image: $IMG_BUSYBOX
        command: ["sh", "-c", "mkdir -p /www && echo $2 > /www/index.html && exec httpd -f -p 80 -h /www"]
YAML
}
kb17_service() { cat <<'YAML'
apiVersion: v1
kind: Service
metadata:
  name: web
spec:
  selector: {app: web}
  ports:
  - port: 80
YAML
}
kb17_rendered() {   # kustomize dir -> "deployment replicas" lines
  kubectl kustomize "$1" 2>/dev/null \
    | awk '/^kind: /{d=($2=="Deployment"); n=""} d && /^  name: /{n=$2} d && /^  replicas: /{print n, $2}'
}
setup_kb17() {
  local d; d="$(kdir kb17)"
  kfresh kb17; reset_ns t1; reset_ns t2
  mkdir -p "$d/t1" "$d/t2/base" "$d/t2/prod"
  kb17_deploy web-current current 2 > "$d/t1/deployment-current.yaml"
  kb17_deploy web-canary canary 2   > "$d/t1/deployment-canary.yaml"
  kb17_service                      > "$d/t1/service.yaml"
  printf 'apiVersion: kustomize.config.k8s.io/v1beta1\nkind: Kustomization\nnamespace: t1\nresources:\n- deployment-current.yaml\n- deployment-canary.yaml\n- service.yaml\n' > "$d/t1/kustomization.yaml"
  kb17_deploy web-current current 1 > "$d/t2/base/deployment-current.yaml"
  kb17_deploy web-canary canary 1   > "$d/t2/base/deployment-canary.yaml"
  kb17_service                      > "$d/t2/base/service.yaml"
  printf 'apiVersion: kustomize.config.k8s.io/v1beta1\nkind: Kustomization\nresources:\n- deployment-current.yaml\n- deployment-canary.yaml\n- service.yaml\n' > "$d/t2/base/kustomization.yaml"
  printf 'apiVersion: kustomize.config.k8s.io/v1beta1\nkind: Kustomization\nnamespace: t2\nresources:\n- ../base\nreplicas:\n- name: web-current\n  count: 5\n- name: web-canary\n  count: 5\n' > "$d/t2/prod/kustomization.yaml"
  kset kb17 base "$(cat "$d"/t2/base/* | cksum)"
  kubectl apply -k "$d/t1" >/dev/null 2>&1
  kubectl apply -k "$d/t2/prod" >/dev/null 2>&1
}
q_kb17() { cat <<EOF
Two canary setups are managed with Kustomize under  $(kdir kb17)
Both have Deployments web-current and web-canary behind Service web.
  • t1/ deploys into Namespace t1. Change it to 4 Pods in total and 0% of
    the traffic to the canary: 4 current, 0 canary.
  • t2/ has a base and a prod overlay and deploys into Namespace t2.
    Change ONLY the prod overlay: 10 Pods in total with 20% canary
    traffic: 8 current, 2 canary.
Apply both with kubectl apply -k and check the result, e.g. by calling
Service web a few times from a temporary Pod.
EOF
}
v_kb17() {
  local d r; d="$(kdir kb17)"
  expect_eq "t1 web-current replicas" "$(jp t1 deploy/web-current '{.spec.replicas}')" "4"
  expect_eq "t1 web-canary replicas" "$(jp t1 deploy/web-canary '{.spec.replicas}')" "0"
  expect_eq "t2 web-current replicas" "$(jp t2 deploy/web-current '{.spec.replicas}')" "8"
  expect_eq "t2 web-canary replicas" "$(jp t2 deploy/web-canary '{.spec.replicas}')" "2"
  r="$(kb17_rendered "$d/t1" | sort | tr '\n' ' ')"
  expect_eq "t1 files render" "$(norm "$r")" "web-canary 0 web-current 4"
  r="$(kb17_rendered "$d/t2/prod" | sort | tr '\n' ' ')"
  expect_eq "t2/prod renders" "$(norm "$r")" "web-canary 2 web-current 8"
  expect_eq "t2/base unchanged" "$(cat "$d"/t2/base/* 2>/dev/null | cksum)" "$(kget kb17 base)"   # ckx: t2/base files are unchanged
  expect_ready t1 deploy/web-current
  expect_ready t2 deploy/web-current
}
s_kb17() { cat <<EOF
cd $(kdir kb17)
k kustomize t1 | grep -E 'name:|replicas:'      # see what is rendered
vi t1/deployment-current.yaml                    # replicas: 4
vi t1/deployment-canary.yaml                     # replicas: 0
k apply -k t1
vi t2/prod/kustomization.yaml                    # replicas: web-current count 8, web-canary count 2
k apply -k t2/prod
k -n t1 get deploy; k -n t2 get deploy
k -n t2 run tmp --rm -i --restart=Never --image=busybox:1 -- sh -c 'for i in \$(seq 10); do wget -qO- web; done'
EOF
}

# --- compatibility layer for the practice tasks --------------------------------
# The original practice script ran everything in one process with a random
# namespace. Here setup, question, check and solution run in different
# processes, so each task gets a fixed namespace (p-<task>) and its own answer
# directory, set by task_env before any of its functions run.
NS=""; ANSWERS="$EXAM_DIR/answers"
addp()     { add "p_$1" "$2" "$3" k8s "$4" "$5" "imperative practice (original ckad-practice.sh)"; }
is_practice_id() { [[ "$1" == p_* ]]; }
task_env() {
  is_practice_id "$1" || return 0
  NS="p-${1#p_}"; NS="${NS//_/-}"
  ANSWERS="$EXAM_DIR/answers/$NS"
}
kn()       { kubectl -n "$NS" "$@"; }
cmdline()  { norm "$(jp "$NS" "$1" "{$2.command[*]} {$2.args[*]}")"; }
envval()   { jp "$NS" "$1" "{$2.env[?(@.name==\"$3\")].value}"; }
canisa()   { kubectl auth can-i "$1" "$2" -n "$NS" --as="system:serviceaccount:$NS:$3" 2>/dev/null; }
wait_pod() {
  kubectl -n "$NS" wait --for=condition=Ready "pod/$1" --timeout="${2:-120}s" >/dev/null 2>&1 \
    || warn "pod $1 is not Ready yet (slow image pull?) — the task may need a moment."
}
pset()     { printf '%s' "$1" > "$STATE_DIR/pdata_$NS"; }
pget()     { cat "$STATE_DIR/pdata_$NS" 2>/dev/null; }
# cluster-scoped objects some practice tasks create ($NS-dev, $NS-high, ...)
delete_ns_prefixed() {   # prefix
  local kind obj
  for kind in clusterrolebinding clusterrole priorityclass namespace; do
    kubectl get "$kind" -o name 2>/dev/null | grep -E "^[a-z.]+/$1-" | while read -r obj; do
      kubectl delete "$obj" --wait=false >/dev/null 2>&1
    done
  done
}
practice_setup() {   # fresh namespace + answer dir, then the task's own setup
  reset_ns "$NS"
  delete_ns_prefixed "$NS"
  rm -rf "$ANSWERS"; mkdir -p "$ANSWERS"
  rm -f "$STATE_DIR/pdata_$NS"
}

###############################################################################
#       IMPERATIVE PRACTICE p_*  (the 52 tasks of the first ckad-practice.sh)
#  A separate mode (--practice): never mixed with exam scenarios or exam mode.
#  Each task runs in its own namespace p-<task>, recreated on first visit.
###############################################################################
###############################################################################
#                                   PODS
###############################################################################
addp pod_run pods 30 "Run a single pod" "kubectl run NAME --image=IMAGE -n NAMESPACE"
q_p_pod_run() { echo "Create a pod named 'nginx' with image 'nginx:1.25' in namespace '$NS'."; }
v_p_pod_run() {
  expect_exists "$NS" pod/nginx || return
  expect_eq "image" "$(jp "$NS" pod/nginx "{$PC.image}")" "nginx:1.25"
}
s_p_pod_run() { echo "k run nginx --image=nginx:1.25 -n $NS"; }

addp pod_labels pods 40 "Pod with labels and a port" "kubectl run accepts -l k1=v1,k2=v2 and --port=N"
q_p_pod_labels() { cat <<EOF
Create a pod 'web' in namespace '$NS':
  - image: nginx:alpine
  - labels: app=web, tier=frontend
  - container port: 80
EOF
}
v_p_pod_labels() {
  expect_exists "$NS" pod/web || return
  expect_eq "image" "$(jp "$NS" pod/web "{$PC.image}")" "nginx:alpine"
  expect_eq "label app" "$(jp "$NS" pod/web '{.metadata.labels.app}')" "web"
  expect_eq "label tier" "$(jp "$NS" pod/web '{.metadata.labels.tier}')" "frontend"
  expect_eq "containerPort" "$(jp "$NS" pod/web "{$PC.ports[0].containerPort}")" "80"
}
s_p_pod_labels() { echo "k run web --image=nginx:alpine -l app=web,tier=frontend --port=80 -n $NS"; }

addp pod_cmd pods 35 "Pod with a custom command" "Everything after -- goes to the container as args (add --command to set .command)"
q_p_pod_cmd() { echo "Create a pod 'busy' (image busybox:1.36) in namespace '$NS' that runs: sleep 3600"; }
v_p_pod_cmd() {
  expect_exists "$NS" pod/busy || return
  expect_eq "image" "$(jp "$NS" pod/busy "{$PC.image}")" "busybox:1.36"
  expect_has "command/args" "$(cmdline pod/busy "$PC")" "sleep 3600"
}
s_p_pod_cmd() { cat <<EOF
k run busy --image=busybox:1.36 -n $NS -- sleep 3600
# to set .command instead of .args:
k run busy --image=busybox:1.36 -n $NS --command -- sleep 3600
EOF
}

addp pod_env pods 45 "Pod with environment variables" "--env=KEY=VALUE (repeat the flag for each variable)"
q_p_pod_env() { cat <<EOF
Create a pod 'envpod' (image busybox:1.36) in namespace '$NS' that runs 'sleep 3600'
with environment variables APP_ENV=prod and LOG_LEVEL=debug.
EOF
}
v_p_pod_env() {
  expect_exists "$NS" pod/envpod || return
  expect_eq "env APP_ENV" "$(envval pod/envpod "$PC" APP_ENV)" "prod"
  expect_eq "env LOG_LEVEL" "$(envval pod/envpod "$PC" LOG_LEVEL)" "debug"
  expect_has "command/args" "$(cmdline pod/envpod "$PC")" "sleep 3600"
}
s_p_pod_env() { echo "k run envpod --image=busybox:1.36 --env=APP_ENV=prod --env=LOG_LEVEL=debug -n $NS -- sleep 3600"; }

addp pod_never pods 35 "One-shot pod (restartPolicy Never)" "--restart=Never"
q_p_pod_never() { echo "Create a pod 'oneshot' (image busybox:1.36) in namespace '$NS' that runs 'echo done' and is never restarted."; }
v_p_pod_never() {
  expect_exists "$NS" pod/oneshot || return
  expect_eq "restartPolicy" "$(jp "$NS" pod/oneshot '{.spec.restartPolicy}')" "Never"
  expect_has "command/args" "$(cmdline pod/oneshot "$PC")" "echo done"
}
s_p_pod_never() { echo "k run oneshot --image=busybox:1.36 --restart=Never -n $NS -- echo done"; }

addp pod_res pods 120 "Pod with requests and limits" 'kubectl run has no resource flags: generate yaml with $do and edit it, or use --overrides'
q_p_pod_res() { cat <<EOF
Create a pod 'limited' (image nginx:1.25) in namespace '$NS' with:
  - requests: cpu=100m, memory=64Mi
  - limits:   cpu=200m, memory=128Mi
EOF
}
v_p_pod_res() {
  expect_exists "$NS" pod/limited || return
  expect_eq "requests.cpu"    "$(jp "$NS" pod/limited "{$PC.resources.requests.cpu}")" "100m"
  expect_eq "requests.memory" "$(jp "$NS" pod/limited "{$PC.resources.requests.memory}")" "64Mi"
  expect_eq "limits.cpu"      "$(jp "$NS" pod/limited "{$PC.resources.limits.cpu}")" "200m"
  expect_eq "limits.memory"   "$(jp "$NS" pod/limited "{$PC.resources.limits.memory}")" "128Mi"
}
s_p_pod_res() { cat <<SOL
# Option A (exam classic): generate, edit, apply
k run limited --image=nginx:1.25 -n $NS \$do > limited.yaml
vi limited.yaml        # add under the container:
#    resources:
#      requests: {cpu: 100m, memory: 64Mi}
#      limits:   {cpu: 200m, memory: 128Mi}
k apply -f limited.yaml

# Option B: one-liner with --overrides
k run limited --image=nginx:1.25 -n $NS --overrides='{"spec":{"containers":[{"name":"limited","image":"nginx:1.25","resources":{"requests":{"cpu":"100m","memory":"64Mi"},"limits":{"cpu":"200m","memory":"128Mi"}}}]}}'
SOL
}

addp pod_label_edit pods 60 "Add, overwrite and remove labels; annotate" "kubectl label (--overwrite to change, KEY- to remove), kubectl annotate"
setup_p_pod_label_edit() { kn run labeled --image=nginx:1.25 -l app=shop,tier=back,temp=yes; }
q_p_pod_label_edit() { cat <<EOF
Pod 'labeled' exists_ns "$NS" in namespace '$NS' with labels app=shop, tier=back, temp=yes.
  - add label env=prod
  - change label tier to 'frontend'
  - remove label 'temp'
  - add annotation owner=team-a
EOF
}
v_p_pod_label_edit() {
  expect_exists "$NS" pod/labeled || return
  expect_eq "label env"  "$(jp "$NS" pod/labeled '{.metadata.labels.env}')" "prod"
  expect_eq "label tier" "$(jp "$NS" pod/labeled '{.metadata.labels.tier}')" "frontend"
  expect_eq "label temp (removed)" "$(jp "$NS" pod/labeled '{.metadata.labels.temp}')" ""
  expect_eq "label app (untouched)" "$(jp "$NS" pod/labeled '{.metadata.labels.app}')" "shop"
  expect_eq "annotation owner" "$(jp "$NS" pod/labeled '{.metadata.annotations.owner}')" "team-a"
}
s_p_pod_label_edit() { cat <<EOF
k label pod labeled env=prod tier=frontend temp- --overwrite -n $NS
k annotate pod labeled owner=team-a -n $NS
EOF
}

addp pod_image_fix pods 30 "Fix a pod's image in place" "kubectl set image pod/NAME CONTAINER=IMAGE (container name = pod name when made with kubectl run)"
setup_p_pod_image_fix() {
  kn run fixme --image=nginx:doesnotexist
  pset "$(jp "$NS" pod/fixme '{.metadata.uid}')"
}
q_p_pod_image_fix() { echo "Pod 'fixme' in namespace '$NS' has a broken image. Change it to 'nginx:1.25' WITHOUT deleting the pod."; }
v_p_pod_image_fix() {
  expect_exists "$NS" pod/fixme || return
  expect_eq "image" "$(jp "$NS" pod/fixme "{$PC.image}")" "nginx:1.25"
  expect_eq "pod UID (not recreated)" "$(jp "$NS" pod/fixme '{.metadata.uid}')" "$(pget)"   # ckx: pod fixme was changed in place, not recreated (same UID)
}
s_p_pod_image_fix() { echo "k set image pod/fixme fixme=nginx:1.25 -n $NS"; }

addp pod_delete pods 15 "Delete a pod immediately" 'Skip the grace period: $now  (= --force --grace-period=0)'
setup_p_pod_delete() { kn run victim --image=busybox:1.36 -- sleep 3600; wait_pod victim 90; }
q_p_pod_delete() { echo "Delete pod 'victim' in namespace '$NS' immediately — don't wait for the 30s grace period."; }
v_p_pod_delete() {
  if exists_ns "$NS" pod/victim; then bad "pod/victim still exists (terminating?)"; else ok "pod/victim is gone"; fi
}
s_p_pod_delete() { echo "k delete pod victim -n $NS \$now"; }

addp pod_query_ip pods 40 "Write a pod's IP to a file" "-o wide, or -o jsonpath='{.status.podIP}'"
setup_p_pod_query_ip() { kn run probe --image=nginx:1.25; wait_pod probe; }
q_p_pod_query_ip() { echo "Write the IP address of pod 'probe' (namespace '$NS') — and nothing else — to $ANSWERS/pod-ip.txt"; }
v_p_pod_query_ip() {
  local ip; ip="$(jp "$NS" pod/probe '{.status.podIP}')"
  [[ -n "$ip" ]] || { bad "pod/probe has no IP yet — wait a moment"; return; }   # ckx: pod/probe has an IP
  expect_eq "$ANSWERS/pod-ip.txt" "$(fileval "$ANSWERS/pod-ip.txt")" "$ip"
}
s_p_pod_query_ip() { echo "k get pod probe -n $NS -o jsonpath='{.status.podIP}' > $ANSWERS/pod-ip.txt"; }

addp pod_logs pods 25 "Save a pod's logs to a file" "kubectl logs NAME > FILE"
setup_p_pod_logs() {
  pset "ckad-$RANDOM$RANDOM"
  kn run talker --image=busybox:1.36 -- sh -c "echo secret-word=$(pget); sleep 3600"
  wait_pod talker
}
q_p_pod_logs() { echo "Save the logs of pod 'talker' (namespace '$NS') to $ANSWERS/talker.log"; }
v_p_pod_logs() {
  [[ -f "$ANSWERS/talker.log" ]] || { bad "$ANSWERS/talker.log does not exist"; return; }   # ckx: talker.log exists
  expect_has "$ANSWERS/talker.log" "$(cat "$ANSWERS/talker.log")" "secret-word=$(pget)"
}
s_p_pod_logs() { echo "k logs talker -n $NS > $ANSWERS/talker.log"; }

addp pod_cm_vol pods 180 "(YAML) Mount a ConfigMap as a volume" 'k run ... $do > pod.yaml, then add spec.volumes[].configMap and container volumeMounts'
setup_p_pod_cm_vol() { kn create configmap web-content --from-literal=index.html='<h1>Hello CKAD</h1>'; }
q_p_pod_cm_vol() { cat <<EOF
ConfigMap 'web-content' exists_ns "$NS" in namespace '$NS'.
Create pod 'cm-pod' (image nginx:1.25) that mounts this ConfigMap as a volume
at /usr/share/nginx/html.
EOF
}
v_p_pod_cm_vol() {
  expect_exists "$NS" pod/cm-pod || return
  expect_has "volumes[].configMap.name" "$(jp "$NS" pod/cm-pod '{.spec.volumes[*].configMap.name}')" "web-content"
  expect_has "volumeMounts[].mountPath" "$(jp "$NS" pod/cm-pod "{$PC.volumeMounts[*].mountPath}")" "/usr/share/nginx/html"
}
s_p_pod_cm_vol() { cat <<SOL
k run cm-pod --image=nginx:1.25 -n $NS \$do > cm-pod.yaml   # then edit, or:
cat <<EOF | k apply -n $NS -f -
apiVersion: v1
kind: Pod
metadata:
  name: cm-pod
spec:
  volumes:
  - name: content
    configMap:
      name: web-content
  containers:
  - name: cm-pod
    image: nginx:1.25
    volumeMounts:
    - name: content
      mountPath: /usr/share/nginx/html
EOF
SOL
}

addp pod_multi pods 150 "(YAML) Multi-container pod" 'Generate a single-container pod with $do and add a second entry under containers:'
q_p_pod_multi() { cat <<EOF
Create pod 'sidecar-pod' in namespace '$NS' with two containers:
  - 'main'   image nginx:1.25
  - 'helper' image busybox:1.36 running 'sleep 3600'
EOF
}
v_p_pod_multi() {
  expect_exists "$NS" pod/sidecar-pod || return
  expect_eq "container count" "$(jp "$NS" pod/sidecar-pod '{.spec.containers[*].name}' | wc -w | tr -d ' ')" "2"
  expect_eq "main image"   "$(jp "$NS" pod/sidecar-pod '{.spec.containers[?(@.name=="main")].image}')" "nginx:1.25"
  expect_eq "helper image" "$(jp "$NS" pod/sidecar-pod '{.spec.containers[?(@.name=="helper")].image}')" "busybox:1.36"
  expect_has "helper command" "$(norm "$(jp "$NS" pod/sidecar-pod '{.spec.containers[?(@.name=="helper")].command[*]} {.spec.containers[?(@.name=="helper")].args[*]}')")" "sleep 3600"
}
s_p_pod_multi() { cat <<SOL
cat <<EOF | k apply -n $NS -f -
apiVersion: v1
kind: Pod
metadata:
  name: sidecar-pod
spec:
  containers:
  - name: main
    image: nginx:1.25
  - name: helper
    image: busybox:1.36
    command: ["sleep", "3600"]
EOF
SOL
}

addp pod_secctx pods 150 "(YAML) Pod securityContext" "Pod-level spec.securityContext.runAsUser; container-level securityContext.allowPrivilegeEscalation"
q_p_pod_secctx() { cat <<EOF
Create pod 'secure' (image busybox:1.36, command 'sleep 3600') in namespace '$NS' that:
  - runs as user ID 1000
  - its container sets allowPrivilegeEscalation: false
EOF
}
v_p_pod_secctx() {
  expect_exists "$NS" pod/secure || return
  local pu cu
  pu="$(jp "$NS" pod/secure '{.spec.securityContext.runAsUser}')"
  cu="$(jp "$NS" pod/secure "{$PC.securityContext.runAsUser}")"
  if [[ "$pu" == 1000 || "$cu" == 1000 ]]; then ok "runAsUser = 1000"; else bad "runAsUser: expected 1000 (pod or container level)"; fi
  expect_eq "allowPrivilegeEscalation" "$(jp "$NS" pod/secure "{$PC.securityContext.allowPrivilegeEscalation}")" "false"
}
s_p_pod_secctx() { cat <<SOL
cat <<EOF | k apply -n $NS -f -
apiVersion: v1
kind: Pod
metadata:
  name: secure
spec:
  securityContext:
    runAsUser: 1000
  containers:
  - name: secure
    image: busybox:1.36
    command: ["sleep", "3600"]
    securityContext:
      allowPrivilegeEscalation: false
EOF
SOL
}

###############################################################################
#                                DEPLOYMENTS
###############################################################################
addp dep_create deployments 30 "Create a deployment" "kubectl create deployment NAME --image=I --replicas=N --port=P"
q_p_dep_create() { echo "Create deployment 'api' in namespace '$NS': image nginx:1.25, 3 replicas, container port 80."; }
v_p_dep_create() {
  expect_exists "$NS" deployment/api || return
  expect_eq "replicas" "$(jp "$NS" deploy/api '{.spec.replicas}')" "3"
  expect_eq "image" "$(jp "$NS" deploy/api "{$DC.image}")" "nginx:1.25"
  expect_eq "containerPort" "$(jp "$NS" deploy/api "{$DC.ports[0].containerPort}")" "80"
}
s_p_dep_create() { echo "k create deploy api --image=nginx:1.25 --replicas=3 --port=80 -n $NS"; }

addp dep_scale deployments 15 "Scale a deployment" "kubectl scale deploy NAME --replicas=N"
setup_p_dep_scale() { kn create deploy frontend --image=nginx:1.25; }
q_p_dep_scale() { echo "Scale deployment 'frontend' in namespace '$NS' to 5 replicas."; }
v_p_dep_scale() { expect_eq "frontend replicas" "$(jp "$NS" deploy/frontend '{.spec.replicas}')" "5"; }
s_p_dep_scale() { echo "k scale deploy frontend --replicas=5 -n $NS"; }

addp dep_image deployments 50 "Update image + record change-cause" "kubectl set image deploy/NAME CONTAINER=IMAGE ; kubectl annotate ... kubernetes.io/change-cause=..."
setup_p_dep_image() { kn create deploy webapp --image=nginx:1.24; }
q_p_dep_image() { cat <<EOF
Deployment 'webapp' in namespace '$NS' runs nginx:1.24 (container name 'nginx').
  - update it to nginx:1.25
  - set annotation kubernetes.io/change-cause="upgrade to 1.25" on the deployment
EOF
}
v_p_dep_image() {
  expect_eq "image" "$(jp "$NS" deploy/webapp "{$DC.image}")" "nginx:1.25"
  expect_eq "change-cause" "$(jp "$NS" deploy/webapp '{.metadata.annotations.kubernetes\.io/change-cause}')" "upgrade to 1.25"
}
s_p_dep_image() { cat <<EOF
k set image deploy/webapp nginx=nginx:1.25 -n $NS
k annotate deploy webapp kubernetes.io/change-cause="upgrade to 1.25" -n $NS
EOF
}

addp dep_rollback deployments 40 "Roll back a broken rollout" "kubectl rollout history / kubectl rollout undo"
setup_p_dep_rollback() {
  kn create deploy shop-api --image=nginx:1.24
  kn rollout status deploy/shop-api --timeout=90s >/dev/null 2>&1
  kn set image deploy/shop-api nginx=nginx:1.25
  kn rollout status deploy/shop-api --timeout=90s >/dev/null 2>&1
  kn set image deploy/shop-api nginx=nginx:9.99-broken
}
q_p_dep_rollback() { echo "The latest rollout of deployment 'shop-api' (namespace '$NS') is broken. Roll it back to the previous revision."; }
v_p_dep_rollback() { expect_eq "shop-api image" "$(jp "$NS" deploy/shop-api "{$DC.image}")" "nginx:1.25"; }
s_p_dep_rollback() { cat <<EOF
k rollout history deploy shop-api -n $NS
k rollout undo deploy shop-api -n $NS        # or --to-revision=2
EOF
}

addp dep_env_cm deployments 45 "Inject a ConfigMap as env vars" "kubectl set env deploy/NAME --from=configmap/CM"
setup_p_dep_env_cm() {
  kn create configmap app-config --from-literal=MODE=fast --from-literal=COLOR=blue
  kn create deploy worker --image=nginx:1.25
}
q_p_dep_env_cm() { echo "Expose all keys of ConfigMap 'app-config' as environment variables in deployment 'worker' (namespace '$NS')."; }
v_p_dep_env_cm() {
  expect_has "configMap reference in pod template" \
    "$(jp "$NS" deploy/worker "{$DC.envFrom[*].configMapRef.name} {$DC.env[*].valueFrom.configMapKeyRef.name}")" "app-config"
}
s_p_dep_env_cm() { echo "k set env deploy/worker --from=configmap/app-config -n $NS"; }

addp dep_res deployments 40 "Set deployment resources" "kubectl set resources deploy NAME --requests=cpu=..,memory=.. --limits=..."
setup_p_dep_res() { kn create deploy heavy --image=nginx:1.25; }
q_p_dep_res() { cat <<EOF
Set resources on deployment 'heavy' (namespace '$NS'):
  requests cpu=100m, memory=128Mi   limits cpu=500m, memory=256Mi
EOF
}
v_p_dep_res() {
  expect_eq "requests.cpu"    "$(jp "$NS" deploy/heavy "{$DC.resources.requests.cpu}")" "100m"
  expect_eq "requests.memory" "$(jp "$NS" deploy/heavy "{$DC.resources.requests.memory}")" "128Mi"
  expect_eq "limits.cpu"      "$(jp "$NS" deploy/heavy "{$DC.resources.limits.cpu}")" "500m"
  expect_eq "limits.memory"   "$(jp "$NS" deploy/heavy "{$DC.resources.limits.memory}")" "256Mi"
}
s_p_dep_res() { echo "k set resources deploy heavy --requests=cpu=100m,memory=128Mi --limits=cpu=500m,memory=256Mi -n $NS"; }

addp dep_sa deployments 40 "Create a ServiceAccount and use it" "kubectl create sa NAME ; kubectl set serviceaccount deploy NAME SA"
setup_p_dep_sa() { kn create deploy runner --image=nginx:1.25; }
q_p_dep_sa() { echo "Create ServiceAccount 'deployer' in namespace '$NS' and make deployment 'runner' use it."; }
v_p_dep_sa() {
  expect_exists "$NS" serviceaccount/deployer
  expect_eq "runner serviceAccountName" "$(jp "$NS" deploy/runner '{.spec.template.spec.serviceAccountName}')" "deployer"
}
s_p_dep_sa() { cat <<EOF
k create sa deployer -n $NS
k set sa deploy runner deployer -n $NS
EOF
}

addp dep_hpa deployments 30 "Autoscale a deployment (HPA)" "kubectl autoscale deploy NAME --min --max --cpu-percent"
setup_p_dep_hpa() { kn create deploy scaler --image=nginx:1.25; }
q_p_dep_hpa() { echo "Autoscale deployment 'scaler' (namespace '$NS'): min 2, max 6 replicas, target CPU utilization 80%."; }
v_p_dep_hpa() {
  expect_exists "$NS" hpa/scaler || return
  expect_eq "minReplicas" "$(jp "$NS" hpa/scaler '{.spec.minReplicas}')" "2"
  expect_eq "maxReplicas" "$(jp "$NS" hpa/scaler '{.spec.maxReplicas}')" "6"
  expect_eq "cpu target" "$(jp "$NS" hpa/scaler '{.spec.metrics[0].resource.target.averageUtilization}{.spec.targetCPUUtilizationPercentage}')" "80"
}
s_p_dep_hpa() { cat <<EOF
k autoscale deploy scaler --min=2 --max=6 --cpu-percent=80 -n $NS
# if your kubectl reports --cpu-percent as deprecated, use: --cpu=80%
EOF
}

addp dep_probe deployments 100 "Add a readiness probe" "kubectl edit deploy NAME, or kubectl patch with a strategic-merge patch (containers merge by name)"
setup_p_dep_probe() { kn create deploy probe-me --image=nginx:1.25; }
q_p_dep_probe() { cat <<EOF
Add a readinessProbe to the 'nginx' container of deployment 'probe-me' (namespace '$NS'):
  httpGet path '/' on port 80, initialDelaySeconds 5, periodSeconds 10
EOF
}
v_p_dep_probe() {
  expect_eq "httpGet.path" "$(jp "$NS" deploy/probe-me "{$DC.readinessProbe.httpGet.path}")" "/"
  expect_eq "httpGet.port" "$(jp "$NS" deploy/probe-me "{$DC.readinessProbe.httpGet.port}")" "80"
  expect_eq "initialDelaySeconds" "$(jp "$NS" deploy/probe-me "{$DC.readinessProbe.initialDelaySeconds}")" "5"
  expect_eq "periodSeconds" "$(jp "$NS" deploy/probe-me "{$DC.readinessProbe.periodSeconds}")" "10"
}
s_p_dep_probe() { cat <<EOF
k patch deploy probe-me -n $NS -p '{"spec":{"template":{"spec":{"containers":[{"name":"nginx","readinessProbe":{"httpGet":{"path":"/","port":80},"initialDelaySeconds":5,"periodSeconds":10}}]}}}}'
# or: k edit deploy probe-me -n $NS
EOF
}

addp dep_restart deployments 15 "Restart a deployment's pods" "kubectl rollout restart"
setup_p_dep_restart() { kn create deploy cache-layer --image=nginx:1.25; }
q_p_dep_restart() { echo "Trigger a rolling restart of all pods of deployment 'cache-layer' (namespace '$NS')."; }
v_p_dep_restart() { expect_set "restartedAt annotation" "$(jp "$NS" deploy/cache-layer '{.spec.template.metadata.annotations.kubectl\.kubernetes\.io/restartedAt}')"; }
s_p_dep_restart() { echo "k rollout restart deploy cache-layer -n $NS"; }

addp ds_create deployments 100 "(YAML) Create a DaemonSet" 'No "create daemonset": generate a Deployment with $do, change kind, delete replicas/strategy/status'
q_p_ds_create() { echo "Create DaemonSet 'logger' in namespace '$NS' running image busybox:1.36 with command 'sleep 3600'."; }
v_p_ds_create() {
  expect_exists "$NS" daemonset/logger || return
  expect_eq "image" "$(jp "$NS" ds/logger "{$DC.image}")" "busybox:1.36"
  expect_has "command/args" "$(cmdline ds/logger "$DC")" "sleep 3600"
}
s_p_ds_create() { cat <<EOF
k create deploy logger --image=busybox:1.36 -n $NS \$do -- sleep 3600 \\
  | sed -e 's/^kind: Deployment/kind: DaemonSet/' -e '/replicas:/d' -e '/strategy:/d' -e '/^status:/d' \\
  | k apply -f -
# exam-style: same generate > ds.yaml, then edit those 4 things in vi
EOF
}

###############################################################################
#                           SERVICES & NETWORKING
###############################################################################
addp svc_expose_pod services 30 "Expose a pod (ClusterIP)" "kubectl expose pod NAME --name=SVC --port=P --target-port=T"
setup_p_svc_expose_pod() { kn run backend --image=nginx:1.25 -l app=backend --port=8080; }
q_p_svc_expose_pod() { echo "Expose pod 'backend' (namespace '$NS') as ClusterIP service 'backend-svc': port 80 -> targetPort 8080."; }
v_p_svc_expose_pod() {
  expect_exists "$NS" service/backend-svc || return
  expect_eq "type" "$(jp "$NS" svc/backend-svc '{.spec.type}')" "ClusterIP"
  expect_eq "port" "$(jp "$NS" svc/backend-svc '{.spec.ports[0].port}')" "80"
  expect_eq "targetPort" "$(jp "$NS" svc/backend-svc '{.spec.ports[0].targetPort}')" "8080"
  expect_eq "selector app" "$(jp "$NS" svc/backend-svc '{.spec.selector.app}')" "backend"
}
s_p_svc_expose_pod() { echo "k expose pod backend --name=backend-svc --port=80 --target-port=8080 -n $NS"; }

addp svc_nodeport services 30 "Expose a deployment as NodePort" "kubectl expose deploy NAME --type=NodePort --port=P --name=SVC"
setup_p_svc_nodeport() { kn create deploy shop --image=nginx:1.25 --port=80; }
q_p_svc_nodeport() { echo "Expose deployment 'shop' (namespace '$NS') as a NodePort service named 'shop-np' on port 80."; }
v_p_svc_nodeport() {
  expect_exists "$NS" service/shop-np || return
  expect_eq "type" "$(jp "$NS" svc/shop-np '{.spec.type}')" "NodePort"
  expect_eq "port" "$(jp "$NS" svc/shop-np '{.spec.ports[0].port}')" "80"
  expect_eq "selector app" "$(jp "$NS" svc/shop-np '{.spec.selector.app}')" "shop"
  expect_set "nodePort" "$(jp "$NS" svc/shop-np '{.spec.ports[0].nodePort}')"
}
s_p_svc_nodeport() { echo "k expose deploy shop --name=shop-np --type=NodePort --port=80 -n $NS"; }

addp svc_create services 25 "kubectl create service" "kubectl create service clusterip NAME --tcp=PORT:TARGET (selector becomes app=NAME)"
q_p_svc_create() { echo "Using 'kubectl create service', create ClusterIP service 'redis' in namespace '$NS' mapping port 6379 -> 6379."; }
v_p_svc_create() {
  expect_exists "$NS" service/redis || return
  expect_eq "type" "$(jp "$NS" svc/redis '{.spec.type}')" "ClusterIP"
  expect_eq "port" "$(jp "$NS" svc/redis '{.spec.ports[0].port}')" "6379"
  expect_eq "targetPort" "$(jp "$NS" svc/redis '{.spec.ports[0].targetPort}')" "6379"
  expect_eq "selector app" "$(jp "$NS" svc/redis '{.spec.selector.app}')" "redis"
}
s_p_svc_create() { echo "k create svc clusterip redis --tcp=6379:6379 -n $NS"; }

addp svc_run_expose services 25 "Pod + service in one command" "kubectl run ... --port=P --expose"
q_p_svc_run_expose() { echo "With ONE command, create pod 'cache' (image redis:7, port 6379) and a ClusterIP service 'cache' for it in namespace '$NS'."; }
v_p_svc_run_expose() {
  expect_exists "$NS" pod/cache || return
  expect_eq "pod image" "$(jp "$NS" pod/cache "{$PC.image}")" "redis:7"
  expect_exists "$NS" service/cache || return
  expect_eq "service port" "$(jp "$NS" svc/cache '{.spec.ports[0].port}')" "6379"
  expect_eq "selector run" "$(jp "$NS" svc/cache '{.spec.selector.run}')" "cache"
}
s_p_svc_run_expose() { echo "k run cache --image=redis:7 --port=6379 --expose -n $NS"; }

addp ing_create services 60 "Create an Ingress" 'kubectl create ingress NAME --rule="host/path*=svc:port"  (trailing * = pathType Prefix)'
q_p_ing_create() { cat <<EOF
Create Ingress 'web-ing' in namespace '$NS':
  host app.example.com, path /api (pathType Prefix) -> service 'api-svc' port 8080
EOF
}
v_p_ing_create() {
  expect_exists "$NS" ingress/web-ing || return
  expect_eq "host" "$(jp "$NS" ing/web-ing '{.spec.rules[0].host}')" "app.example.com"
  expect_eq "path" "$(jp "$NS" ing/web-ing '{.spec.rules[0].http.paths[0].path}')" "/api"
  expect_eq "pathType" "$(jp "$NS" ing/web-ing '{.spec.rules[0].http.paths[0].pathType}')" "Prefix"
  expect_eq "backend service" "$(jp "$NS" ing/web-ing '{.spec.rules[0].http.paths[0].backend.service.name}')" "api-svc"
  expect_eq "backend port" "$(jp "$NS" ing/web-ing '{.spec.rules[0].http.paths[0].backend.service.port.number}')" "8080"
}
s_p_ing_create() { echo "k create ingress web-ing --rule=\"app.example.com/api*=api-svc:8080\" -n $NS"; }

addp netpol_deny services 90 "(YAML) Default-deny ingress NetworkPolicy" "No imperative command: podSelector {} + policyTypes [Ingress] + no ingress rules"
q_p_netpol_deny() { echo "Create NetworkPolicy 'default-deny-ingress' in namespace '$NS' that denies all ingress traffic to all pods."; }
v_p_netpol_deny() {
  expect_exists "$NS" networkpolicy/default-deny-ingress || return
  expect_eq "podSelector (all pods)" "$(jp "$NS" netpol/default-deny-ingress '{.spec.podSelector}')" "{}"
  expect_has "policyTypes" "$(jp "$NS" netpol/default-deny-ingress '{.spec.policyTypes[*]}')" "Ingress"
  case "$(jp "$NS" netpol/default-deny-ingress '{.spec.ingress}')" in
    ""|"[]") ok "no ingress rules (deny all)";;
    *) bad "ingress rules present — a deny-all policy has none";;
  esac
}
s_p_netpol_deny() { cat <<SOL
cat <<EOF | k apply -n $NS -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-ingress
spec:
  podSelector: {}
  policyTypes: [Ingress]
EOF
SOL
}

addp netpol_allow services 150 "(YAML) Allow traffic between labelled pods" "spec.podSelector selects the TARGET pods; ingress.from.podSelector selects the CLIENTS"
q_p_netpol_allow() { cat <<EOF
Create NetworkPolicy 'db-allow-frontend' in namespace '$NS' that applies to pods with
label app=db and allows ingress ONLY from pods with label app=frontend on TCP port 5432.
EOF
}
v_p_netpol_allow() {
  local n=netpol/db-allow-frontend
  expect_exists "$NS" networkpolicy/db-allow-frontend || return
  expect_eq "podSelector app" "$(jp "$NS" $n '{.spec.podSelector.matchLabels.app}')" "db"
  expect_eq "from podSelector app" "$(jp "$NS" $n '{.spec.ingress[0].from[0].podSelector.matchLabels.app}')" "frontend"
  expect_eq "port" "$(jp "$NS" $n '{.spec.ingress[0].ports[0].port}')" "5432"
}
s_p_netpol_allow() { cat <<SOL
cat <<EOF | k apply -n $NS -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: db-allow-frontend
spec:
  podSelector:
    matchLabels: {app: db}
  policyTypes: [Ingress]
  ingress:
  - from:
    - podSelector:
        matchLabels: {app: frontend}
    ports:
    - protocol: TCP
      port: 5432
EOF
SOL
}

###############################################################################
#                         CONFIGMAPS & SECRETS
###############################################################################
addp cm_literal config 30 "ConfigMap from literals" "kubectl create cm NAME --from-literal=K=V (repeat)"
q_p_cm_literal() { echo "Create ConfigMap 'app-cfg' in namespace '$NS' with ENV=prod and TIMEOUT=30."; }
v_p_cm_literal() {
  expect_exists "$NS" configmap/app-cfg || return
  expect_eq "ENV" "$(jp "$NS" cm/app-cfg '{.data.ENV}')" "prod"
  expect_eq "TIMEOUT" "$(jp "$NS" cm/app-cfg '{.data.TIMEOUT}')" "30"
}
s_p_cm_literal() { echo "k create cm app-cfg --from-literal=ENV=prod --from-literal=TIMEOUT=30 -n $NS"; }

addp cm_file config 35 "ConfigMap from a file with a custom key" "--from-file=KEY=PATH"
setup_p_cm_file() { printf 'db.host=db.local\ndb.port=5432\ncache.enabled=true\n' > "$WORKDIR/app.properties"; }
q_p_cm_file() { echo "Create ConfigMap 'file-cfg' in namespace '$NS' from file $WORKDIR/app.properties, stored under the key 'config.properties'."; }
v_p_cm_file() {
  expect_exists "$NS" configmap/file-cfg || return
  expect_has "key config.properties" "$(jp "$NS" cm/file-cfg '{.data.config\.properties}')" "db.host=db.local"
}
s_p_cm_file() { echo "k create cm file-cfg --from-file=config.properties=$WORKDIR/app.properties -n $NS"; }

addp cm_envfile config 35 "ConfigMap from an env file" "--from-env-file=PATH (each line becomes its own key)"
setup_p_cm_envfile() { printf 'DB_HOST=db.local\nDB_PORT=5432\n' > "$WORKDIR/app.env"; }
q_p_cm_envfile() { echo "Create ConfigMap 'env-cfg' in namespace '$NS' where each line of $WORKDIR/app.env becomes its own key."; }
v_p_cm_envfile() {
  expect_exists "$NS" configmap/env-cfg || return
  expect_eq "DB_HOST" "$(jp "$NS" cm/env-cfg '{.data.DB_HOST}')" "db.local"
  expect_eq "DB_PORT" "$(jp "$NS" cm/env-cfg '{.data.DB_PORT}')" "5432"
}
s_p_cm_envfile() { echo "k create cm env-cfg --from-env-file=$WORKDIR/app.env -n $NS"; }

addp secret_generic config 30 "Generic secret" "kubectl create secret generic NAME --from-literal=K=V"
q_p_secret_generic() { echo "Create Secret 'db-creds' in namespace '$NS' with username=admin and password=S3cr3t."; }
v_p_secret_generic() {
  expect_exists "$NS" secret/db-creds || return
  expect_eq "username" "$(jp "$NS" secret/db-creds '{.data.username}' | base64 --decode 2>/dev/null)" "admin"
  expect_eq "password" "$(jp "$NS" secret/db-creds '{.data.password}' | base64 --decode 2>/dev/null)" "S3cr3t"
}
s_p_secret_generic() { echo "k create secret generic db-creds --from-literal=username=admin --from-literal=password=S3cr3t -n $NS"; }

addp secret_tls config 30 "TLS secret" "kubectl create secret tls NAME --cert=FILE --key=FILE"
setup_p_secret_tls() {
  if command -v openssl >/dev/null 2>&1; then
    openssl req -x509 -nodes -newkey rsa:2048 -days 1 -subj "/CN=web.example.com" \
      -keyout "$WORKDIR/tls.key" -out "$WORKDIR/tls.crt" >/dev/null 2>&1
  else
    warn "openssl not found — put your own cert/key at $WORKDIR/tls.crt and $WORKDIR/tls.key"
  fi
}
q_p_secret_tls() { echo "Create TLS Secret 'web-tls' in namespace '$NS' from $WORKDIR/tls.crt and $WORKDIR/tls.key."; }
v_p_secret_tls() {
  expect_exists "$NS" secret/web-tls || return
  expect_eq "type" "$(jp "$NS" secret/web-tls '{.type}')" "kubernetes.io/tls"
}
s_p_secret_tls() { echo "k create secret tls web-tls --cert=$WORKDIR/tls.crt --key=$WORKDIR/tls.key -n $NS"; }

addp secret_docker config 45 "Docker registry secret" "kubectl create secret docker-registry NAME --docker-server --docker-username --docker-password --docker-email"
q_p_secret_docker() { cat <<EOF
Create an image-pull Secret 'regcred' in namespace '$NS':
  server registry.example.com, user ckad, password pass123, email ckad@example.com
EOF
}
v_p_secret_docker() {
  expect_exists "$NS" secret/regcred || return
  expect_eq "type" "$(jp "$NS" secret/regcred '{.type}')" "kubernetes.io/dockerconfigjson"
  local d; d="$(jp "$NS" secret/regcred '{.data.\.dockerconfigjson}' | base64 --decode 2>/dev/null)"
  expect_has ".dockerconfigjson" "$d" "registry.example.com"
  expect_has ".dockerconfigjson" "$d" '"username":"ckad"'
}
s_p_secret_docker() { echo "k create secret docker-registry regcred --docker-server=registry.example.com --docker-username=ckad --docker-password=pass123 --docker-email=ckad@example.com -n $NS"; }

addp pod_secret_env config 120 "(YAML) Env var from a Secret key" 'Generate the pod with $do, add env[].valueFrom.secretKeyRef (name + key)'
setup_p_pod_secret_env() { kn create secret generic db-secret --from-literal=password=hunter2; }
q_p_pod_secret_env() { cat <<EOF
Secret 'db-secret' exists_ns "$NS" in namespace '$NS'. Create pod 'secret-pod' (image busybox:1.36,
command 'sleep 3600') with env var DB_PASS taken from key 'password' of that secret.
EOF
}
v_p_pod_secret_env() {
  expect_exists "$NS" pod/secret-pod || return
  expect_eq "DB_PASS secretKeyRef.name" "$(jp "$NS" pod/secret-pod "{$PC.env[?(@.name==\"DB_PASS\")].valueFrom.secretKeyRef.name}")" "db-secret"
  expect_eq "DB_PASS secretKeyRef.key"  "$(jp "$NS" pod/secret-pod "{$PC.env[?(@.name==\"DB_PASS\")].valueFrom.secretKeyRef.key}")" "password"
}
s_p_pod_secret_env() { cat <<SOL
cat <<EOF | k apply -n $NS -f -
apiVersion: v1
kind: Pod
metadata:
  name: secret-pod
spec:
  containers:
  - name: secret-pod
    image: busybox:1.36
    command: ["sleep", "3600"]
    env:
    - name: DB_PASS
      valueFrom:
        secretKeyRef:
          name: db-secret
          key: password
EOF
SOL
}

###############################################################################
#                              JOBS & CRONJOBS
###############################################################################
addp job_create jobs 30 "Create a Job" "kubectl create job NAME --image=I -- CMD ARGS"
q_p_job_create() { echo "Create Job 'hello' in namespace '$NS' (image busybox:1.36) that runs: echo hello ckad"; }
v_p_job_create() {
  expect_exists "$NS" job/hello || return
  expect_eq "image" "$(jp "$NS" job/hello "{$DC.image}")" "busybox:1.36"
  expect_has "command" "$(cmdline job/hello "$DC")" "echo hello ckad"
}
s_p_job_create() { echo "k create job hello --image=busybox:1.36 -n $NS -- echo hello ckad"; }

addp job_completions jobs 100 "(YAML) Job with completions/parallelism" 'k create job ... $do > job.yaml, then add completions, parallelism, backoffLimit under the Job spec'
q_p_job_completions() { cat <<EOF
Create Job 'batch' in namespace '$NS' (image busybox:1.36, command 'echo hi') that
needs 4 completions, runs 2 pods in parallel and has backoffLimit 2.
EOF
}
v_p_job_completions() {
  expect_exists "$NS" job/batch || return
  expect_eq "completions" "$(jp "$NS" job/batch '{.spec.completions}')" "4"
  expect_eq "parallelism" "$(jp "$NS" job/batch '{.spec.parallelism}')" "2"
  expect_eq "backoffLimit" "$(jp "$NS" job/batch '{.spec.backoffLimit}')" "2"
}
s_p_job_completions() { cat <<EOF
k create job batch --image=busybox:1.36 -n $NS \$do -- echo hi > job.yaml
vi job.yaml   # under the top-level spec: add
#   completions: 4
#   parallelism: 2
#   backoffLimit: 2
k apply -f job.yaml
EOF
}

addp cron_create jobs 40 "Create a CronJob" 'kubectl create cronjob NAME --image=I --schedule="..." -- CMD'
q_p_cron_create() { echo "Create CronJob 'tick' in namespace '$NS' (image busybox:1.36) running 'date' every 5 minutes."; }
v_p_cron_create() {
  expect_exists "$NS" cronjob/tick || return
  expect_eq "schedule" "$(jp "$NS" cronjob/tick '{.spec.schedule}')" "*/5 * * * *"
  expect_eq "image" "$(jp "$NS" cronjob/tick "{$CC.image}")" "busybox:1.36"
  expect_has "command" "$(cmdline cronjob/tick "$CC")" "date"
}
s_p_cron_create() { echo "k create cronjob tick --image=busybox:1.36 --schedule=\"*/5 * * * *\" -n $NS -- date"; }

addp job_from_cron jobs 20 "Trigger a CronJob manually" "kubectl create job NAME --from=cronjob/CJ"
setup_p_job_from_cron() { kn create cronjob nightly --image=busybox:1.36 --schedule="0 2 * * *" -- echo nightly; }
q_p_job_from_cron() { echo "Run CronJob 'nightly' (namespace '$NS') right now by creating a Job named 'manual-1' from it."; }
v_p_job_from_cron() {
  expect_exists "$NS" job/manual-1 || return
  expect_eq "created from cronjob" "$(jp "$NS" job/manual-1 '{.metadata.annotations.cronjob\.kubernetes\.io/instantiate}')" "manual"
}
s_p_job_from_cron() { echo "k create job manual-1 --from=cronjob/nightly -n $NS"; }

###############################################################################
#                                    RBAC
###############################################################################
addp sa_create rbac 15 "Create a ServiceAccount" "kubectl create sa NAME"
q_p_sa_create() { echo "Create ServiceAccount 'build-bot' in namespace '$NS'."; }
v_p_sa_create() { expect_exists "$NS" serviceaccount/build-bot; }
s_p_sa_create() { echo "k create sa build-bot -n $NS"; }

addp role_create rbac 35 "Create a Role" "kubectl create role NAME --verb=a,b --resource=x"
q_p_role_create() { echo "Create Role 'pod-reader' in namespace '$NS' allowing get, list and watch on pods."; }
v_p_role_create() {
  expect_exists "$NS" role/pod-reader || return
  local verbs; verbs="$(jp "$NS" role/pod-reader '{.rules[*].verbs[*]}')"
  expect_has "resources" "$(jp "$NS" role/pod-reader '{.rules[*].resources[*]}')" "pods"
  expect_has "verbs" "$verbs" "get"; expect_has "verbs" "$verbs" "list"; expect_has "verbs" "$verbs" "watch"
}
s_p_role_create() { echo "k create role pod-reader --verb=get,list,watch --resource=pods -n $NS"; }

addp rolebinding rbac 40 "Bind a Role to a ServiceAccount" "kubectl create rolebinding NAME --role=R --serviceaccount=NS:SA"
setup_p_rolebinding() {
  kn create sa build-bot
  kn create role pod-reader --verb=get,list,watch --resource=pods
}
q_p_rolebinding() { echo "Role 'pod-reader' and ServiceAccount 'build-bot' exist in '$NS'. Bind them with RoleBinding 'read-pods'."; }
v_p_rolebinding() {
  expect_exists "$NS" rolebinding/read-pods || return
  expect_eq "roleRef" "$(jp "$NS" rolebinding/read-pods '{.roleRef.name}')" "pod-reader"
  expect_eq "can-i list pods as build-bot" "$(canisa list pods build-bot)" "yes"
}
s_p_rolebinding() { echo "k create rolebinding read-pods --role=pod-reader --serviceaccount=$NS:build-bot -n $NS"; }

addp clusterrole rbac 75 "ClusterRole + ClusterRoleBinding" "kubectl create clusterrole / clusterrolebinding --clusterrole=CR --serviceaccount=NS:SA"
q_p_clusterrole() { cat <<EOF
  - create ServiceAccount 'viewer' in namespace '$NS'
  - create ClusterRole '$NS-node-viewer' allowing get, list, watch on nodes
  - bind it to the SA with ClusterRoleBinding '$NS-node-viewer-bind'
EOF
}
v_p_clusterrole() {
  expect_exists "$NS" serviceaccount/viewer || return
  expect_eq "binding roleRef" "$(jpc "clusterrolebinding/$NS-node-viewer-bind" '{.roleRef.name}')" "$NS-node-viewer"
  expect_eq "can-i list nodes as viewer" \
    "$(kubectl auth can-i list nodes --as="system:serviceaccount:$NS:viewer" 2>/dev/null)" "yes"
}
s_p_clusterrole() { cat <<EOF
k create sa viewer -n $NS
k create clusterrole $NS-node-viewer --verb=get,list,watch --resource=nodes
k create clusterrolebinding $NS-node-viewer-bind --clusterrole=$NS-node-viewer --serviceaccount=$NS:viewer
EOF
}

addp can_i rbac 45 "Check permissions with auth can-i" "kubectl auth can-i VERB RESOURCE --as=system:serviceaccount:NS:SA -n NS"
setup_p_can_i() {
  kn create sa robot
  kn create role deploy-mgr --verb=create,get,list --resource=deployments
  kn create rolebinding robot-deploy --role=deploy-mgr --serviceaccount="$NS:robot"
}
q_p_can_i() { cat <<EOF
Check whether ServiceAccount 'robot' in namespace '$NS' can
  (1) create deployments   (2) delete deployments   in that namespace.
Write the two answers (yes/no), one per line, to $ANSWERS/can-i.txt
EOF
}
v_p_can_i() { expect_eq "$ANSWERS/can-i.txt" "$(fileval "$ANSWERS/can-i.txt")" "yes no"; }
s_p_can_i() { cat <<EOF
k auth can-i create deploy -n $NS --as=system:serviceaccount:$NS:robot  > $ANSWERS/can-i.txt
k auth can-i delete deploy -n $NS --as=system:serviceaccount:$NS:robot >> $ANSWERS/can-i.txt
EOF
}

###############################################################################
#                   NAMESPACES, QUOTAS, PDB, PRIORITYCLASS
###############################################################################
addp ns_create cluster 25 "Namespace with a label" "kubectl create ns NAME ; kubectl label ns NAME k=v"
q_p_ns_create() { echo "Create namespace '$NS-dev' and give it the label env=dev."; }
v_p_ns_create() { expect_eq "namespace $NS-dev label env" "$(jpc "namespace/$NS-dev" '{.metadata.labels.env}')" "dev"; }
s_p_ns_create() { cat <<EOF
k create ns $NS-dev
k label ns $NS-dev env=dev
EOF
}

addp quota cluster 45 "ResourceQuota" "kubectl create quota NAME --hard=pods=N,requests.cpu=...,..."
q_p_quota() { echo "Create ResourceQuota 'compute-q' in namespace '$NS': pods=10, requests.cpu=2, requests.memory=2Gi, limits.cpu=4."; }
v_p_quota() {
  expect_exists "$NS" resourcequota/compute-q || return
  expect_eq "pods" "$(jp "$NS" quota/compute-q '{.spec.hard.pods}')" "10"
  expect_eq "requests.cpu" "$(jp "$NS" quota/compute-q '{.spec.hard.requests\.cpu}')" "2"
  expect_eq "requests.memory" "$(jp "$NS" quota/compute-q '{.spec.hard.requests\.memory}')" "2Gi"
  expect_eq "limits.cpu" "$(jp "$NS" quota/compute-q '{.spec.hard.limits\.cpu}')" "4"
}
s_p_quota() { echo "k create quota compute-q --hard=pods=10,requests.cpu=2,requests.memory=2Gi,limits.cpu=4 -n $NS"; }

addp pdb cluster 30 "PodDisruptionBudget" "kubectl create pdb NAME --selector=k=v --min-available=N"
q_p_pdb() { echo "Create PodDisruptionBudget 'web-pdb' in namespace '$NS' for pods labelled app=web, keeping at least 2 available."; }
v_p_pdb() {
  expect_exists "$NS" pdb/web-pdb || return
  expect_eq "minAvailable" "$(jp "$NS" pdb/web-pdb '{.spec.minAvailable}')" "2"
  expect_eq "selector app" "$(jp "$NS" pdb/web-pdb '{.spec.selector.matchLabels.app}')" "web"
}
s_p_pdb() { echo "k create pdb web-pdb --selector=app=web --min-available=2 -n $NS"; }

addp priorityclass cluster 35 "PriorityClass" "kubectl create priorityclass NAME --value=N --description=..."
q_p_priorityclass() { echo "Create PriorityClass '$NS-high' with value 100000 and description 'ckad high priority'."; }
v_p_priorityclass() {
  expect_eq "value" "$(jpc "priorityclass/$NS-high" '{.value}')" "100000"
  expect_eq "description" "$(jpc "priorityclass/$NS-high" '{.description}')" "ckad high priority"
}
s_p_priorityclass() { echo "k create priorityclass $NS-high --value=100000 --description=\"ckad high priority\""; }


###############################################################################
#                            SESSION ENGINE
#  State lives in $STATE_DIR as small files, so the question pane, the console
#  pane and the tmux status bar (three separate processes) share it.
###############################################################################
st()   { cat "$STATE_DIR/$1" 2>/dev/null || printf '%s' "${2:-}"; }
sset() { printf '%s\n' "$2" > "$STATE_DIR/$1"; }
now()  { date +%s; }
bump_rev() { sset rev $(( $(st rev 0) + 1 )); }
is_exam()  { [[ "$(st exam_mode 0)" == 1 ]]; }
is_practice_session() { [[ "$(st set exam)" == practice ]]; }
mode_label() { if is_exam; then echo EXAM; elif is_practice_session; then echo PRACTICE; else echo TRAINER; fi; }
queue_ids() { cat "$STATE_DIR/queue" 2>/dev/null; }

log_result() { # id status seconds target
  [[ -f "$RESULTS_FILE" ]] || echo "timestamp,task,status,seconds,target" > "$RESULTS_FILE"
  printf '%s,%s,%s,%s,%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" "$3" "$4" >> "$RESULTS_FILE"
}

# time spent on a task: stored total + the running interval if it's current
task_spent() {
  local t; t="$(st "time_$1" 0)"
  if [[ "$1" == "$(st id)" && -f "$STATE_DIR/enter_ts" ]]; then t=$(( t + $(now) - $(st enter_ts "$(now)") )); fi
  printf '%d' "$t"
}
leave_task() {
  local id; id="$(st id)"
  [[ -n "$id" && -f "$STATE_DIR/enter_ts" ]] || return 0
  sset "time_$id" "$(task_spent "$id")"
  rm -f "$STATE_DIR/enter_ts"
}

# Which kubectl contexts exist / which is current — cached in the state dir
# (the question pane redraws often) and refreshed whenever the task changes.
refresh_ctx_state() {
  kubectl config get-contexts -o name > "$STATE_DIR/contexts" 2>/dev/null
  kubectl config current-context > "$STATE_DIR/current_ctx" 2>/dev/null
}
has_ctx() { grep -qx -- "$1" "$STATE_DIR/contexts" 2>/dev/null; }

context_note() {
  local want="${T_CTX[$1]}" cur
  kubectl config get-contexts -o name 2>/dev/null | grep -qx "$want" || return 0
  cur="$(kubectl config current-context 2>/dev/null)"
  [[ "$cur" == "$want" ]] || printf '  %s⚠ current context is %s — the task said: kubectl config use-context %s%s\n' "$YLW" "$cur" "$want" "$RST"
}

run_setup() {
  local id="$1"
  if [[ "$AUTO_CONTEXT" == 1 ]] && kubectl config get-contexts -o name 2>/dev/null | grep -qx "${T_CTX[$id]}"; then
    kubectl config use-context "${T_CTX[$id]}" >/dev/null 2>&1
  fi
  task_env "$id"
  {
    is_practice_id "$id" && practice_setup
    if declare -F "setup_$id" >/dev/null; then "setup_$id"; fi
  } > "$STATE_DIR/setup_$id.log" 2>&1
  touch "$STATE_DIR/setup_$id"
}

# Go to queue position <idx>. Setup runs only on the first visit (or on
# 'reset'), so prev/next/goto never wipe your work — earlier versions re-ran setup each time.
enter_task() {
  local idx="$1" force="${2:-0}" total id
  total="$(st total 1)"
  (( idx < 1 )) && idx=1
  (( idx > total )) && idx=$total
  id="$(sed -n "${idx}p" "$STATE_DIR/queue")"
  leave_task
  sset idx "$idx"; sset id "$id"; sset mode task
  if (( force )); then
    rm -f "$STATE_DIR/setup_$id" "$STATE_DIR/status_$id" "$STATE_DIR/sol_$id" \
          "$STATE_DIR/last_check_$id" "$STATE_DIR/time_$id"
  fi
  if [[ ! -f "$STATE_DIR/setup_$id" ]]; then
    printf '%sPreparing %s (%s)...%s\n' "$DIM" "$id" "${T_TITLE[$id]}" "$RST"
    run_setup "$id"
  fi
  sset enter_ts "$(now)"
  refresh_ctx_state
  bump_rev
  printf '%s▶ %s/%s %s%s — %s' "$GRN" "$idx" "$total" "$id" "$RST" "${T_TITLE[$id]}"
  if has_ctx "${T_CTX[$id]}"; then printf '   %s(context: %s)%s' "$DIM" "${T_CTX[$id]}" "$RST"; fi
  echo
}

run_verify() { _FAILED=0; _OKS=0; _BADS=0; task_env "$1"; "v_$1"; }

do_check() {
  local id el tgt status prev f
  id="$(st id)"; el="$(task_spent "$id")"; tgt="${T_TGT[$id]}"
  f="$STATE_DIR/last_check_$id"
  {
    context_note "$id"
    run_verify "$id"
    if (( _FAILED == 0 )); then
      if (( el <= tgt )); then printf '\n%s★ PASSED in %s (target %s)%s\n' "$GRN$BLD" "$(fmt_time "$el")" "$(fmt_time "$tgt")" "$RST"
      else printf '\n%s✔ PASSED in %s — %s over the %s target%s\n' "$YLW$BLD" "$(fmt_time "$el")" "$(fmt_time $(( el - tgt )))" "$(fmt_time "$tgt")" "$RST"; fi
    else
      printf '\n%s✘ %d of %d checks failing%s\n' "$RED$BLD" "$_BADS" "$(( _OKS + _BADS ))" "$RST"
    fi
  } > "$f" 2>&1
  prev="$(st "status_$id")"
  if (( _FAILED == 0 )); then
    status=PASS; [[ -f "$STATE_DIR/sol_$id" ]] && status="PASS*"
    [[ "$prev" == PASS* ]] || log_result "$id" "$status" "$el" "$tgt"
  else
    status=FAIL
  fi
  sset "status_$id" "$status"
  cat "$f"
  bump_rev
}

do_grade() {
  local w; w="$(queue_id_width)"
  local id i=0 n=0 sum=0 pct el passed=0 report="$STATE_DIR/grade.txt" mark score verdict
  leave_task
  printf '%sGrading every task...%s\n' "$DIM" "$RST"
  {
    printf '%s%-3s %-*s %5s %6s  %s%s\n' "$BLD" "#" "$w" "TASK" "SCORE" "TIME" "TITLE" "$RST"
    while IFS= read -r id; do
      i=$((i + 1)); n=$((n + 1))
      el="$(st "time_$id" 0)"
      if [[ ! -f "$STATE_DIR/setup_$id" ]]; then
        pct=0; mark="${DIM}·${RST}"
        printf '%-3s %-*s %4s%% %6s  %s %s(not opened)%s\n' "$i" "$w" "$id" 0 "$(fmt_time "$el")" "${T_TITLE[$id]}" "$DIM" "$RST"
        sset "status_$id" FAIL
      else
        run_verify "$id" > "$STATE_DIR/grade_$id.txt" 2>&1
        if (( _OKS + _BADS > 0 )); then pct=$(( _OKS * 100 / (_OKS + _BADS) )); else pct=0; fi
        if (( _FAILED == 0 )); then mark="$GRN"; passed=$((passed + 1)); sset "status_$id" PASS; else mark="$RED"; sset "status_$id" FAIL; fi
        printf '%-3s %-*s %s%4s%%%s %6s  %s\n' "$i" "$w" "$id" "$mark" "$pct" "$RST" "$(fmt_time "$el")" "${T_TITLE[$id]}"
        log_result "$id" "$([[ $_FAILED == 0 ]] && echo EXAM-PASS || echo EXAM-FAIL)" "$el" "${T_TGT[$id]}"
      fi
      sum=$((sum + pct))
    done < "$STATE_DIR/queue"
    score=$(( n > 0 ? sum / n : 0 ))
    if (( score >= PASS_MARK )); then verdict="${GRN}${BLD}PASS${RST}"; else verdict="${RED}${BLD}FAIL${RST}"; fi
    printf '\nScore %s%d%%%s (partial credit per check, pass mark %d%%) — %s\n' "$BLD" "$score" "$RST" "$PASS_MARK" "$verdict"
    printf 'Fully solved %d/%d. Time used %s.\n' "$passed" "$n" "$(fmt_hms $(( $(now) - $(st session_start "$(now)") )))"
    printf '%sDetails per task: %s/grade_<id>.txt%s\n' "$DIM" "$STATE_DIR" "$RST"
  } > "$report"
  touch "$STATE_DIR/graded"
  cat "$report"
  sset mode grade
  sset enter_ts "$(now)"
  bump_rev
}

queue_id_width() { awk 'length > w { w = length } END { print (w < 4 ? 4 : w) }' "$STATE_DIR/queue" 2>/dev/null || echo 4; }

do_overview() {
  local w; w="$(queue_id_width)"
  local id i=0 s mark cur
  cur="$(st id)"
  # STATE is last-but-one and padded by hand: printf widths count bytes, not glyphs
  printf '%s%-3s %-*s %6s  %-6s %s%s\n' "$BLD" "#" "$w" "TASK" "TIME" "STATE" "TITLE" "$RST"
  while IFS= read -r id; do
    i=$((i + 1))
    s="$(st "status_$id")"
    if   [[ "$s" == PASS  ]] && ! is_exam; then mark="${GRN}✔ pass${RST}"
    elif [[ "$s" == PASS* ]] && ! is_exam; then mark="${YLW}✔ sol ${RST}"
    elif [[ "$s" == FAIL  ]] && ! is_exam; then mark="${RED}✘ fail${RST}"
    elif [[ -f "$STATE_DIR/setup_$id" ]];  then mark="○ open"
    else mark="${DIM}· new ${RST}"; fi
    if [[ -f "$STATE_DIR/flag_$id" ]]; then mark="$mark ${YLW}⚑${RST}"; else mark="$mark  "; fi
    printf '%-3s %s%-*s%s %6s  %s %s\n' "$i" "$([[ $id == "$cur" ]] && echo "$BLD")" "$w" "$id" "$RST" "$(fmt_time "$(task_spent "$id")")" "$mark" "${T_TITLE[$id]}"
  done < "$STATE_DIR/queue"
}

status_line() {   # tmux status-right content
  local id idx total el tgt left passed=0 x ttl
  id="$(st id)"; [[ -n "$id" ]] || return 0
  idx="$(st idx 1)"; total="$(st total 1)"
  el="$(task_spent "$id")"; tgt="${T_TGT[$id]:-0}"
  ttl="$(st exam_seconds 0)"
  left=$(( ttl - ($(now) - $(st session_start "$(now)")) ))
  for x in "$STATE_DIR"/status_*; do [[ -f "$x" ]] && [[ "$(cat "$x")" == PASS* ]] && passed=$((passed + 1)); done
  printf '#[bold]%s#[nobold] %s/%s │ ' "$id" "$idx" "$total"
  if (( el > tgt )); then printf '#[fg=colour203]'; else printf '#[fg=colour114]'; fi
  printf 'task %s/%s#[default] │ ' "$(fmt_time "$el")" "$(fmt_time "$tgt")"
  if (( left < 0 )); then printf '#[fg=colour203]time over by %s#[default]' "$(fmt_hms $(( -left )))"
  elif (( left < 900 )); then printf '#[fg=colour221]time %s left#[default]' "$(fmt_hms "$left")"
  else printf 'time %s left' "$(fmt_hms "$left")"; fi
  is_exam || printf ' │ ✔ %d' "$passed"
  printf ' '
}

render_question_pane() {
  local noclear="${1:-0}" id idx total mode layout cols pane_hint
  id="$(st id)"; [[ -n "$id" ]] || { echo "starting..."; return; }
  idx="$(st idx 1)"; total="$(st total 1)"; mode="$(st mode task)"
  layout="$(st layout left-right)"; cols="$(pane_cols)"
  case "$layout" in top-bottom) pane_hint="bottom" ;; single) pane_hint="console" ;; *) pane_hint="right" ;; esac
  task_env "$id"

  (( noclear )) || clear
  # collapsed pane (a few lines high): one-line summary only
  if [[ "$layout" != single ]] && (( $(tput lines 2>/dev/null || echo 40) <= 6 )); then
    local s mark=""; s="$(st "status_$id")"
    if ! is_exam; then
      [[ "$s" == PASS* ]] && mark="${GRN}✔ solved${RST}  "
      [[ "$s" == FAIL  ]] && mark="${RED}✘ failing${RST}  "
    fi
    local head="Q$idx/$total $id " room
    room=$(( $(tput cols 2>/dev/null || echo 40) - ${#head} - 1 ))
    (( room < 5 )) && room=5
    printf '%s%s%s%s%s%s\n' "$BLD$CYN" "$head" "$RST" "$BLD" "${T_TITLE[$id]:0:$room}" "$RST"
    printf '%s%sx%s expand question  %s(or Ctrl-b e)%s\n' "$mark" "$YLW" "$RST" "$DIM" "$RST"
    return
  fi
  if (( cols < 52 )); then
    printf '%s%sQ%s/%s%s %s%s%s %s%s%s%s\n' "$BLD" "$CYN" "$idx" "$total" "$RST" "$BLU" "${T_CAT[$id]}" "$RST" \
      "$DIM" "$(fmt_time "${T_TGT[$id]}")" "$RST" "$([[ -f "$STATE_DIR/flag_$id" ]] && echo " ${YLW}⚑${RST}")"
  else
    printf '%s%s CKAD %s%s  Question %s of %s   %s%s%s   target %s%s\n' "$BLD" "$CYN" "$(mode_label)" "$RST" \
      "$idx" "$total" "$BLU" "${T_CAT[$id]}" "$RST" "$(fmt_time "${T_TGT[$id]}")" \
      "$([[ -f "$STATE_DIR/flag_$id" ]] && echo "  ${YLW}⚑ flagged${RST}")"
  fi
  printf '%s%s%s  %s(%s)%s\n' "$BLD" "${T_TITLE[$id]}" "$RST" "$DIM" "$id" "$RST"
  hr
  if has_ctx "${T_CTX[$id]}"; then
    printf '%sSet configuration context:%s\n  %s$ kubectl config use-context %s%s\n\n' "$DIM" "$RST" "$YLW" "${T_CTX[$id]}" "$RST"
  else
    # exam contexts not configured: the step isn't needed on a single cluster
    printf '%s' "$DIM"
    printf 'Context: %s (exam would say: use-context %s — that context could not be created; just work in the current one)\n' \
      "$(st current_ctx '?')" "${T_CTX[$id]}" | wrap_text "$cols"
    printf '%s\n' "$RST"
  fi
  if [[ "$id" == d* ]]; then
    # drills: show the answer directory once, then bare file names
    printf '%sAnswer files go in:%s\n  %s/\n\n' "$DIM" "$RST" "$(dd "$id")"
    "q_$id" | sed "s#$(dd "$id")/##g" | wrap_text "$cols"
  elif is_practice_id "$id"; then
    printf '%sNamespace:%s %s%s%s\n' "$DIM" "$RST" "$BLD" "$NS" "$RST"
    if "q_$id" | grep -qF "$ANSWERS/"; then printf '%sAnswer files go in:%s\n  %s/\n' "$DIM" "$RST" "$ANSWERS"; fi
    echo
    "q_$id" | sed "s#$ANSWERS/##g" | wrap_text "$cols"
  else
    "q_$id" | wrap_text "$cols"
  fi
  [[ -n "${T_SRC[$id]}" ]] && printf '\n%s%s %s%s\n' "$DIM" "$([[ "$id" == [qd][0-9]* ]] && echo PDF: || echo Source:)" "${T_SRC[$id]}" "$RST"
  echo

  if [[ "$mode" == *hint* ]]; then section_bar "$YLW$BLD" "HINT"; printf '%s%s%s\n\n' "$YLW" "${T_HINT[$id]}" "$RST"; fi
  if [[ "$mode" == *sol* ]]; then section_bar "$CYN$BLD" "SOLUTION"; printf '%s' "$CYN"; "s_$id"; printf '%s\n' "$RST"; fi
  if [[ "$mode" == grade && -s "$STATE_DIR/grade.txt" ]]; then section_bar "$MAG$BLD" "EXAM RESULT"; cat "$STATE_DIR/grade.txt"; echo; fi
  if ! is_exam && [[ -s "$STATE_DIR/last_check_$id" ]]; then section_bar "$MAG$BLD" "LAST CHECK"; cat "$STATE_DIR/last_check_$id"; echo; fi

  hr
  if is_exam; then
    printf '%s%s:%s %sn%sext %sp%srev %sgoto N%s %sflag%s %so%sverview %sgrade%s %squit%s\n' "$BLD" "$pane_hint" "$RST" \
      "$BLU" "$RST" "$BLU" "$RST" "$BLU" "$RST" "$YLW" "$RST" "$DIM" "$RST" "$GRN" "$RST" "$RED" "$RST"
  elif (( cols < 52 )); then
    printf '%s%s:%s %sc%sheck %sh%sint %ssol%s %sn%sext %sp%srev %so%sverview %sreset%s %sq%suit\n' "$BLD" "$pane_hint" "$RST" \
      "$GRN" "$RST" "$YLW" "$RST" "$CYN" "$RST" "$BLU" "$RST" "$BLU" "$RST" "$DIM" "$RST" "$YLW" "$RST" "$RED" "$RST"
  else
    printf '%sType in the %s pane:%s %scheck%s (c)  %shint%s (h)  %ssol%s  %snext%s (n)  %sprev%s (p)  %sgoto N|id%s\n' "$BLD" "$pane_hint" "$RST" \
      "$GRN" "$RST" "$YLW" "$RST" "$CYN" "$RST" "$BLU" "$RST" "$BLU" "$RST" "$BLU" "$RST"
    printf '  %soverview%s (o)  %sflag%s  %sreset%s  %stask%s (t)  %slayout%s  %sgrade%s  %squit%s (q)\n' \
      "$DIM" "$RST" "$YLW" "$RST" "$YLW" "$RST" "$DIM" "$RST" "$MAG" "$RST" "$GRN" "$RST" "$RED" "$RST"
  fi
  if [[ "$layout" != single ]]; then
    printf '%sx%s%s expand/collapse this pane (Ctrl-b e)  scroll: wheel / Ctrl-b [%s\n' "$YLW" "$RST" "$DIM" "$RST"
    if [[ "$(tm show-options -gv mouse 2>/dev/null)" == on ]]; then
      printf '%smouse: tmux · terminal copy/paste: hold Shift · mouse = switch back%s\n' "$DIM" "$RST"
    else
      printf '%scopy/paste: your terminal · scroll: Ctrl-b [ · mouse = tmux mouse%s\n' "$DIM" "$RST"
    fi
  fi
}

pane_question_loop() {
  local last_rev="" last_size="" cur_rev size tick=0
  # The question pane prepares the first task itself, so nothing depends on
  # the console's rc file (an early version: a user alias broke it -> stuck on 'starting...').
  if [[ -z "$(st id)" ]]; then
    clear; printf '%sSetting up the first task...%s\n' "$DIM" "$RST"
    enter_task 1
  else
    sset enter_ts "$(now)"
  fi
  while [[ -f "$STATE_DIR/active" ]]; do
    cur_rev="$(st rev 0)"
    size="$(tput cols 2>/dev/null)x$(tput lines 2>/dev/null)"
    if [[ "$cur_rev" != "$last_rev" || "$size" != "$last_size" ]]; then
      render_question_pane
      last_rev="$cur_rev"; last_size="$size"
    fi
    if (( tick % 2 == 0 )); then status_line > "$STATE_DIR/statusbar.tmp" 2>/dev/null && mv -f "$STATE_DIR/statusbar.tmp" "$STATE_DIR/statusbar"; fi
    tick=$((tick + 1))
    sleep 0.5
  done
}

finish_session() {
  local id
  [[ -f "$STATE_DIR/active" ]] || return 0
  if is_exam && [[ ! -f "$STATE_DIR/graded" ]]; then do_grade > /dev/null; fi
  leave_task
  { do_overview; echo; [[ -s "$STATE_DIR/grade.txt" ]] && tail -n 3 "$STATE_DIR/grade.txt"; } > "$STATE_DIR/summary.txt" 2>&1
  # hooks that undo cluster-wide side effects (CPU burner, PV, node label)
  while IFS= read -r id; do
    [[ -f "$STATE_DIR/setup_$id" ]] && declare -F "clean_$id" >/dev/null && { task_env "$id"; "clean_$id" >/dev/null 2>&1; }
  done < "$STATE_DIR/queue"
  rm -f "$STATE_DIR/active"
}

render_if_single() {
  [[ "$(st layout)" == single ]] || return 0
  echo; render_question_pane 1
}

# default question pane share: 33% of the width side by side, 40% of the height stacked
q_default_pct() {
  if [[ "$(st layout)" == top-bottom ]]; then echo "${QUESTION_SIZE:-40}"; else echo "${QUESTION_SIZE:-33}"; fi
}

# normal | expanded | collapsed  (collapsed = 3 lines stacked / 20% side by side)
resize_question() {
  local q_pane layout win n
  q_pane="$(st q_pane)"; layout="$(st layout)"
  [[ -n "$q_pane" && "$layout" != single ]] || return 0
  if [[ "$layout" == top-bottom ]]; then
    win="$(tm display -p -t "$q_pane" '#{window_height}' 2>/dev/null)"; win="${win:-40}"
    case "$1" in
      expanded)  n=$(( win * 80 / 100 )) ;;
      collapsed) n=3 ;;
      *)         n=$(( win * $(q_default_pct) / 100 )) ;;
    esac
    tm resize-pane -t "$q_pane" -y "$n" >/dev/null 2>&1
  else
    win="$(tm display -p -t "$q_pane" '#{window_width}' 2>/dev/null)"; win="${win:-120}"
    case "$1" in
      expanded)  n=$(( win * 60 / 100 )) ;;
      collapsed) n=$(( win * 20 / 100 )) ;;
      *)         n=$(( win * $(q_default_pct) / 100 )) ;;
    esac
    tm resize-pane -t "$q_pane" -x "$n" >/dev/null 2>&1
  fi
  sset qsize "$1"
  bump_rev
}

cmd_internal() {
  local action="${1:-}"; shift || true
  [[ -f "$STATE_DIR/queue" ]] || die "no active session"
  local idx total id m line
  idx="$(st idx 1)"; total="$(st total 1)"; id="$(st id)"
  # No task loaded yet (the question pane is still starting): wait for it a
  # little, then load task 1 ourselves — never index T_* with an empty id.
  if [[ -z "$id" && "$action" != start && "$action" != quit ]]; then
    local i
    for ((i = 0; i < 20; i++)); do id="$(st id)"; [[ -n "$id" ]] && break; sleep 0.5; done
    if [[ -z "$id" ]]; then enter_task 1; id="$(st id)"; fi
    idx="$(st idx 1)"
    [[ -n "$id" ]] || die "could not load the first task (see $STATE_DIR/setup_*.log)"
  fi
  # a new question should be readable: un-collapse the question pane
  case "$action" in
    next|prev|goto|reset) [[ "$(st qsize normal)" == collapsed ]] && resize_question normal ;;
  esac
  case "$action" in
    start)
      if [[ -n "$id" ]]; then sset enter_ts "$(now)"; bump_rev; else enter_task 1; fi
      render_if_single ;;
    check)
      if is_exam; then echo "${YLW}Exam mode: no feedback until you 'grade'.${RST}"; return 0; fi
      do_check ;;
    hint)
      if is_exam; then echo "${YLW}Exam mode: no hints.${RST}"; return 0; fi
      m="$(st mode task)"; [[ "$m" == *hint* ]] || sset mode "$m+hint"
      bump_rev; printf '%sHint:%s %s\n' "$YLW" "$RST" "${T_HINT[$id]}" ;;
    sol)
      if is_exam; then echo "${YLW}Exam mode: solutions appear after 'grade'.${RST}"; return 0; fi
      m="$(st mode task)"; [[ "$m" == *sol* ]] || sset mode "$m+sol"
      touch "$STATE_DIR/sol_$id"; bump_rev
      [[ "$(st layout)" == single ]] || echo "${DIM}Solution shown in the question pane (task is now recorded as PASS*).${RST}" ;;
    task)  sset mode task; bump_rev; render_if_single ;;
    next)  if (( idx < total )); then enter_task $(( idx + 1 )); render_if_single; else echo "${YLW}Last question ($idx/$total). 'overview' or 'grade'/'quit'.${RST}"; fi ;;
    prev)  if (( idx > 1 )); then enter_task $(( idx - 1 )); render_if_single; else echo "${YLW}Already on the first question.${RST}"; fi ;;
    goto)
      [[ -n "${1:-}" ]] || { echo "Usage: goto <number|id>"; return 1; }
      if [[ "$1" =~ ^[0-9]+$ ]]; then enter_task "$1"
      elif line="$(grep -nx "$1" "$STATE_DIR/queue" | cut -d: -f1)" && [[ -n "$line" ]]; then enter_task "$line"
      else echo "${RED}'$1' is not in this session.${RST}"; return 1; fi
      render_if_single ;;
    reset)
      echo "${YLW}Recreating the scenario for $id (your changes for it are discarded)...${RST}"
      enter_task "$idx" 1; render_if_single ;;
    flag)
      if [[ -f "$STATE_DIR/flag_$id" ]]; then rm -f "$STATE_DIR/flag_$id"; echo "unflagged $id"; else touch "$STATE_DIR/flag_$id"; echo "${YLW}⚑ flagged $id${RST}"; fi
      bump_rev ;;
    overview) do_overview ;;
    autocheck)   # run silently after every console command; report only a fresh pass
      is_exam && return 0
      [[ "$(st "status_$id")" == PASS* ]] && return 0
      run_verify "$id" >/dev/null 2>&1
      if (( _FAILED == 0 )); then echo; do_check; fi ;;
    auto)
      if is_exam; then echo "${YLW}Exam mode: no auto-check.${RST}"; return 0; fi
      if [[ -f "$STATE_DIR/auto" ]]; then rm -f "$STATE_DIR/auto"; echo "auto-check ${YLW}off${RST} — type 'check' yourself"
      else touch "$STATE_DIR/auto"; echo "auto-check ${GRN}on${RST} — the task is checked after every command"; fi ;;
    grade)
      do_grade
      if is_exam; then sset exam_mode 0; echo "${DIM}Exam over: check/hint/sol are now enabled to review your answers.${RST}"; fi
      render_if_single ;;
    layout)
      local cur_l
      cur_l="$(st layout left-right)"
      [[ "$cur_l" == single ]] && { echo "No layout in --no-tmux mode."; return 0; }
      if [[ "$cur_l" == top-bottom ]]; then
        sset layout left-right
        tm select-layout -t "$TMUX_SESSION" even-horizontal >/dev/null 2>&1
      else
        sset layout top-bottom
        tm select-layout -t "$TMUX_SESSION" even-vertical >/dev/null 2>&1
      fi
      resize_question normal
      echo "${CYN}Layout: $(st layout)${RST}" ;;
    mouse)  # tmux mouse off = the terminal's own selection; on = tmux selection + clipboard
      [[ "$(st layout)" == single ]] && { echo "No tmux in --no-tmux mode: select text normally."; return 0; }
      local msg
      if [[ "$(tm show-options -gv mouse 2>/dev/null)" == on ]]; then
        tm set-option -g mouse off
        msg="Mouse → your terminal: copy/paste works as usual. Scroll the question: Ctrl-b [ (q to leave) or x to enlarge it."
        echo "${YLW}${msg}${RST}"
      else
        tm set-option -g mouse on
        msg="Mouse → tmux (this session only): wheel scroll, click panes. Your terminal's own copy/paste: hold Shift while selecting / right-clicking (Option in iTerm2, Fn in Terminal.app)."
        echo "${GRN}${msg}${RST}"
      fi
      tm display-message -d 4000 "$msg" 2>/dev/null
      bump_rev ;;
    size)   # expand | collapse | normal | toggle
      local want="${1:-toggle}"
      [[ "$(st layout)" == single ]] && { echo "No panes in --no-tmux mode — 'task' prints the question."; return 0; }
      if [[ "$want" == toggle ]]; then
        if [[ "$(st qsize normal)" == expanded ]]; then want=collapsed; else want=expanded; fi
      fi
      resize_question "$want" ;;
    quit)
      finish_session      # the summary is printed by after_session once tmux/the shell exits
      if [[ "$(st layout)" != single ]]; then tm kill-session -t "$TMUX_SESSION" 2>/dev/null; fi ;;
    *) echo "unknown command: $action" ;;
  esac
}

write_work_bashrc() {
  local q; q="$(printf '%q' "$SCRIPT_PATH")"
  cat > "$STATE_DIR/bashrc" <<EOF
[[ -f "\$HOME/.bashrc" ]] && source "\$HOME/.bashrc"
export CKAD_WORKDIR=$(printf '%q' "$WORKDIR") CKAD_EXAM_DIR=$(printf '%q' "$EXAM_DIR") CKAD_RESULTS=$(printf '%q' "$RESULTS_FILE")
export CKAD_IMG_BUSYBOX=$(printf '%q' "$IMG_BUSYBOX") CKAD_IMG_KUBECTL=$(printf '%q' "$IMG_KUBECTL") CKAD_AUTO_CONTEXT=$AUTO_CONTEXT
export do="--dry-run=client -o yaml"
export now="--force --grace-period=0"
alias k=kubectl
if command -v vim >/dev/null 2>&1; then export EDITOR=vim KUBE_EDITOR=vim; fi
if command -v kubectl >/dev/null 2>&1; then
  source <(kubectl completion bash 2>/dev/null) 2>/dev/null
  complete -o default -F __start_kubectl k 2>/dev/null
fi
# Your ~/.bashrc may alias these names (e.g. alias p='ps aux'); an alias is
# expanded inside 'p() {...}' and breaks the whole file. Remove the aliases
# and use the 'function' keyword, whose name is never alias-expanded.
unalias _ckad check c hint h sol task t next n prev p goto g reset flag overview o grade layout \
        expand collapse x mouse auto list stats quit q 2>/dev/null
function _ckad   { command bash $q --internal "\$@"; }
function check   { _ckad check; }
function c       { _ckad check; }
function hint    { _ckad hint; }
function h       { _ckad hint; }
function sol     { _ckad sol; }
function task    { _ckad task; }
function t       { _ckad task; }
function next    { _ckad next; }
function n       { _ckad next; }
function prev    { _ckad prev; }
function p       { _ckad prev; }
function goto    { _ckad goto "\$@"; }
function g       { _ckad goto "\$@"; }
function reset   { _ckad reset; }
function flag    { _ckad flag; }
function overview { _ckad overview; }
function o       { _ckad overview; }
function grade   { _ckad grade; }
function layout  { _ckad layout; }
function mouse   { _ckad mouse; }
function auto    { _ckad auto; }
function expand  { _ckad size expanded; }
function collapse { _ckad size collapsed; }
function x       { _ckad size toggle; }
function list    { command bash $q -l; }
function stats   { command bash $q -s; }
function quit    { _ckad quit; exit 0; }
function q       { quit; }
trap '_ckad quit >/dev/null 2>&1' EXIT
# auto-check: after each new command (not empty Enter, not trainer commands),
# verify silently and announce when the task passes
__ckad_last=""
function __ckad_auto {
  [[ -f "$STATE_DIR/auto" ]] || return 0
  local h cmd
  h="\$(HISTTIMEFORMAT= history 1)"
  if [[ "\$__ckad_last" == __init__ ]]; then __ckad_last="\$h"; return 0; fi
  [[ "\$h" == "\$__ckad_last" ]] && return 0
  __ckad_last="\$h"
  read -r _ cmd _ <<< "\$h"
  case "\$cmd" in
    ""|check|c|hint|h|sol|task|t|next|n|prev|p|goto|g|reset|flag|overview|o|grade|layout|mouse|auto|expand|collapse|x|list|stats) return 0 ;;
  esac
  _ckad autocheck
}
# bash loads the history file after this rc file: the first prompt only records it
__ckad_last="__init__"
PROMPT_COMMAND="__ckad_auto\${PROMPT_COMMAND:+; \$PROMPT_COMMAND}"
PS1='\[\e[36m\][\$(cat "$STATE_DIR/id" 2>/dev/null) \$(kubectl config current-context 2>/dev/null)]\[\e[0m\] \W \\$ '
cd $(printf '%q' "$WORKDIR")
printf '\e[32mConsole ready.\e[0m Commands: check hint sol next prev goto overview flag reset x(expand/collapse) mouse auto quit\n'
[[ -f "$STATE_DIR/auto" ]] && printf 'Auto-check is \e[32mon\e[0m: each command is followed by a silent check (auto = off)\n'
if [[ "\$(tmux show-options -gv mouse 2>/dev/null)" == on ]]; then
  printf 'tmux mouse mode is on (CKAD_MOUSE=on): for your terminal'"'"'s copy/paste hold Shift (Option in iTerm2). mouse = switch\n'
else
  printf 'Copy/paste: as usual in your terminal. Scroll the question: Ctrl-b [ or x to enlarge it. tmux mouse mode: mouse\n'
fi
EOF
}

init_session() {   # ids...
  local id sum=0 mins
  mkdir -p "$WORKDIR" "$EXAM_DIR" "$DRILL_DIR"
  rm -rf "$STATE_DIR"; mkdir -p "$STATE_DIR"
  printf '%s\n' "$@" > "$STATE_DIR/queue"
  sset total "$#"; sset idx 1; sset id ""; sset mode task; sset rev 0
  sset exam_mode "$EXAM_MODE"
  sset set "$SET"
  sset title "$SESSION_TITLE"
  # auto-check after every console command: on for practice (like the original script)
  if [[ "$SET" == practice && "${CKAD_AUTOCHECK:-1}" != 0 ]]; then touch "$STATE_DIR/auto"; fi
  sset session_start "$(now)"
  for id in "$@"; do sum=$((sum + T_TGT[$id])); done
  if [[ -n "$EXAM_MINUTES" ]]; then mins="$EXAM_MINUTES"
  else mins=$(( (sum + 59) / 60 )); (( mins > 120 )) && mins=120; fi
  sset exam_seconds $(( mins * 60 ))
  touch "$STATE_DIR/active"
  write_work_bashrc
}

resolve_layout() {
  if [[ "$LAYOUT" == top-bottom || "$LAYOUT" == left-right ]]; then printf '%s' "$LAYOUT"; return; fi
  local cols lines
  cols="$(tput cols 2>/dev/null || echo 120)"; lines="$(tput lines 2>/dev/null || echo 36)"
  # portrait phone / narrow terminal -> stack the panes (character cells are ~2x taller than wide)
  if (( cols < 100 || lines * 2 > cols )); then printf 'top-bottom'; else printf 'left-right'; fi
}

is_ssh() { [[ -n "${SSH_CONNECTION:-}${SSH_TTY:-}${SSH_CLIENT:-}" ]]; }
default_mouse() {   # on | off — off unless CKAD_MOUSE=on
  if [[ "$MOUSE_MODE" == on ]]; then echo on; else echo off; fi
}

# Command that puts stdin on the system clipboard of the machine you're looking at.
# Over SSH a local tool would fill the remote clipboard, so rely on OSC 52 there.
clipboard_cmd() {
  [[ -n "${SSH_CONNECTION:-}${SSH_TTY:-}" ]] && return 0
  if   command -v pbcopy >/dev/null 2>&1; then echo "pbcopy"
  elif [[ -n "${WAYLAND_DISPLAY:-}" ]] && command -v wl-copy >/dev/null 2>&1; then echo "wl-copy"
  elif [[ -n "${DISPLAY:-}" ]] && command -v xclip >/dev/null 2>&1; then echo "xclip -selection clipboard -in"
  elif [[ -n "${DISPLAY:-}" ]] && command -v xsel  >/dev/null 2>&1; then echo "xsel --clipboard --input"
  elif command -v clip.exe >/dev/null 2>&1; then echo "clip.exe"
  elif command -v termux-clipboard-set >/dev/null 2>&1; then echo "termux-clipboard-set"
  fi
}

tmux_at_least() {   # major minor
  local v maj min
  v="$(tmux -V 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' | head -1)"
  maj="${v%%.*}"; min="${v#*.}"
  [[ -n "$maj" ]] || return 1
  (( maj > $1 || (maj == $1 && min >= $2) ))
}

# Mouse selection that stays highlighted and lands in the system clipboard.
# tmux's defaults copy only to its own buffer and clear the selection when the
# button is released (double-click: after 0.3 s), which looks like the screen
# "refreshing" the selection away.
setup_tmux_copy() {
  local clip copy cancel tbl
  clip="$(clipboard_cmd)"
  if tmux_at_least 3 2; then
    if [[ -n "$clip" ]]; then copy=(copy-pipe-no-clear "$clip"); else copy=(copy-selection-no-clear); fi
  else
    if [[ -n "$clip" ]]; then copy=(copy-pipe "$clip"); else copy=(copy-selection); fi
  fi
  if [[ -n "$clip" ]]; then cancel=(copy-pipe-and-cancel "$clip"); else cancel=(copy-selection-and-cancel); fi

  # OSC 52: also hand the text to the terminal (iTerm2, kitty, WezTerm, Windows
  # Terminal, Termux...; Terminal.app ignores it, pbcopy covers the Mac)
  tm set-option -s set-clipboard on >/dev/null 2>&1
  tm set-option -as terminal-features ',*:clipboard' >/dev/null 2>&1

  # From a shell, a bare ';' would END bind-key; tmux needs a literal '\;' to
  # keep the following commands inside the binding.
  local S='\;'
  for tbl in copy-mode copy-mode-vi; do
    tm bind-key -T "$tbl" MouseDragEnd1Pane send-keys -X "${copy[@]}"
    tm bind-key -T "$tbl" DoubleClick1Pane select-pane "$S" send-keys -X select-word "$S" send-keys -X "${copy[@]}"
    tm bind-key -T "$tbl" TripleClick1Pane select-pane "$S" send-keys -X select-line "$S" send-keys -X "${copy[@]}"
    # keyboard in copy mode (Ctrl-b [): y / Enter copy and leave; q / Escape just leave
    tm bind-key -T "$tbl" y     send-keys -X "${cancel[@]}"
    tm bind-key -T "$tbl" Enter send-keys -X "${cancel[@]}"
  done
  tm bind-key -T copy-mode Escape send-keys -X cancel
  tm bind-key -T root DoubleClick1Pane select-pane -t = "$S" copy-mode "$S" send-keys -X select-word "$S" send-keys -X "${copy[@]}"
  tm bind-key -T root TripleClick1Pane select-pane -t = "$S" copy-mode "$S" send-keys -X select-line "$S" send-keys -X "${copy[@]}"

  # Ctrl+V, Cmd+V and right-click belong to your terminal: they paste from your
  # PC clipboard, and the trainer never intercepts them. No extra shortcuts.
  local k
  tm unbind-key -T root C-v 2>/dev/null
  # Right-click: tmux's default opens pop-up menus (Kill / Swap / Zoom pane...)
  # on panes and on the status bar. Remove them all, so a right-click can never
  # kill the console. With tmux mouse ON the terminal can't paste on right-click
  # (it sends the click to tmux) — Shift+right-click / Shift+Insert usually do.
  for k in MouseDown3Pane M-MouseDown3Pane MouseDown3Status MouseDown3StatusLeft MouseDown3StatusRight \
           M-MouseDown3Status M-MouseDown3StatusLeft M-MouseDown3StatusRight; do
    tm unbind-key -T root "$k" 2>/dev/null
  done
  for tbl in copy-mode copy-mode-vi; do tm unbind-key -T "$tbl" MouseDown3Pane 2>/dev/null; done
  # apps that use the mouse themselves (vim with mouse=a) still get right-clicks
  tm bind-key -T root MouseDown3Pane if-shell -F -t = '#{mouse_any_flag}' 'select-pane -t = ; send-keys -M'
  tm unbind-key '<' 2>/dev/null; tm unbind-key '>' 2>/dev/null
  # prefix + m : same as the console command 'mouse' (switch who owns the mouse)
  tm bind-key m run-shell -b "$(printf '%q ' env "CKAD_WORKDIR=$WORKDIR" "CKAD_EXAM_DIR=$EXAM_DIR" \
    "CKAD_RESULTS=$RESULTS_FILE" bash "$SCRIPT_PATH" --internal mouse) >/dev/null 2>&1"
  sset clipboard "${clip:-osc52}"
}

launch_tmux_session() {
  command -v tmux >/dev/null 2>&1 || die "tmux not found (Termux: --termux-setup), or use --no-tmux"
  local layout split q_pct work_pct cols lines q_pane work_pane envs
  layout="$(resolve_layout)"
  if [[ "$layout" == top-bottom ]]; then split=-v; q_pct="${QUESTION_SIZE:-40}"; else split=-h; q_pct="${QUESTION_SIZE:-33}"; fi
  work_pct=$(( 100 - q_pct ))
  init_session "$@"
  sset layout "$layout"; sset qsize normal

  cols="$(tput cols 2>/dev/null || echo 120)"; lines="$(tput lines 2>/dev/null || echo 40)"
  tm kill-session -t "$TMUX_SESSION" 2>/dev/null
  envs=(env "CKAD_WORKDIR=$WORKDIR" "CKAD_EXAM_DIR=$EXAM_DIR" "CKAD_RESULTS=$RESULTS_FILE"
        "CKAD_IMG_BUSYBOX=$IMG_BUSYBOX" "CKAD_IMG_KUBECTL=$IMG_KUBECTL" "CKAD_QUESTION_SIZE=$QUESTION_SIZE"
        "CKAD_AUTO_CONTEXT=$AUTO_CONTEXT")

  # pane ids (not indexes) so custom base-index/pane-base-index settings don't matter
  q_pane="$(env -u TMUX tmux -L "$TMUX_SOCKET" new-session -d -P -F '#{pane_id}' -x "$cols" -y "$lines" \
    -s "$TMUX_SESSION" -n CKAD "${envs[@]}" bash "$SCRIPT_PATH" --pane-question)" || die "failed to start tmux"
  sset q_pane "$q_pane"
  tm set-option -g mouse "$(default_mouse)" >/dev/null 2>&1   # before the console starts (its welcome reads it)
  # -l N% needs tmux >= 3.1 (-p was removed in 3.4); fall back for older versions
  work_pane="$(tm split-window "$split" -P -F '#{pane_id}' -t "$q_pane" -l "${work_pct}%" \
      "${envs[@]}" bash --rcfile "$STATE_DIR/bashrc" -i 2>/dev/null)" \
    || work_pane="$(tm split-window "$split" -P -F '#{pane_id}' -t "$q_pane" -p "$work_pct" \
      "${envs[@]}" bash --rcfile "$STATE_DIR/bashrc" -i 2>/dev/null)" \
    || die "failed to split the tmux window"
  sset work_pane "$work_pane"
  resize_question normal     # exact 33% / 40% regardless of rounding

  # The trainer runs on its own tmux server (-L $TMUX_SOCKET), so these options
  # and the key binding never change your normal tmux setup.
  # Mouse: over SSH (RoyalTS, PuTTY, ...) tmux can't reach your PC's clipboard,
  # and with mouse on it swallows the terminal's right-click paste. So leave
  # the mouse to the terminal there; locally (Mac/Linux desktop) use tmux mode.
  tm set-option -g mouse "$(default_mouse)" >/dev/null 2>&1
  tm set-option -g history-limit 10000 >/dev/null 2>&1
  tm set-option -g status-interval 1 >/dev/null 2>&1
  tm set-option -g status-style "bg=colour235,fg=colour250" >/dev/null 2>&1
  tm set-option -g status-left " #[fg=colour51,bold]CKAD $(mode_label)#[default]${SESSION_TITLE:+ │ $SESSION_TITLE} " >/dev/null 2>&1
  tm set-option -g status-left-length 48 >/dev/null 2>&1
  tm set-option -g status-right "#(cat '$STATE_DIR/statusbar' 2>/dev/null)" >/dev/null 2>&1
  tm set-option -g status-right-length 90 >/dev/null 2>&1
  tm set-option -g window-status-format "" >/dev/null 2>&1
  tm set-option -g window-status-current-format "" >/dev/null 2>&1
  # prefix + e : expand / collapse the question pane from either pane
  tm bind-key e run-shell -b "$(printf '%q ' "${envs[@]}" bash "$SCRIPT_PATH" --internal size toggle) >/dev/null 2>&1" >/dev/null 2>&1
  setup_tmux_copy >/dev/null 2>&1
  if [[ -n "${TMUX:-}" ]]; then
    # nested inside your own tmux: give the trainer Ctrl-a so Ctrl-b keeps working for the outer one
    tm set-option -g prefix C-a >/dev/null 2>&1
    tm bind-key C-a send-prefix >/dev/null 2>&1
    warn "You're inside tmux: the trainer's prefix is Ctrl-a (Ctrl-a e expands the question)."
  fi
  tm select-pane -t "$work_pane"

  env -u TMUX tmux -L "$TMUX_SOCKET" attach-session -t "$TMUX_SESSION"
  after_session
}

# Re-attach a running session. Key bindings live in the tmux server, so apply
# the current copy/paste setup first (an older session keeps old bindings).
attach_existing() {
  tm has-session -t "$TMUX_SESSION" 2>/dev/null || die "no running session"
  setup_tmux_copy >/dev/null 2>&1
  env -u TMUX tmux -L "$TMUX_SOCKET" attach-session -t "$TMUX_SESSION"
  after_session
}

after_session() {
  if [[ -s "$STATE_DIR/summary.txt" && ! -f "$STATE_DIR/active" ]]; then
    printf '\n%sSession summary%s\n' "$BLD" "$RST"; cat "$STATE_DIR/summary.txt"
    printf '%sResults: %s   (stats: %s -s)%s\n' "$DIM" "$RESULTS_FILE" "$(basename "$SCRIPT_PATH")" "$RST"
  elif tm has-session -t "$TMUX_SESSION" 2>/dev/null; then
    printf 'Session still running (detached). Re-attach: %s --attach\n' "$(basename "$SCRIPT_PATH")"
  fi
}

run_no_tmux() {
  init_session "$@"
  sset layout single
  echo "${YLW}Single-terminal mode: the question is printed above your prompt; 'task' shows it again.${RST}"
  cmd_internal start
  bash --rcfile "$STATE_DIR/bashrc" -i
  after_session
}

###############################################################################
#                                 CLI
###############################################################################
show_stats() {
  [[ -f "$RESULTS_FILE" ]] || { echo "No results yet ($RESULTS_FILE)."; return; }
  printf '%s%-22s %6s %6s %7s %7s %7s%s\n' "$BLD" TASK TRIES PASS BEST AVG TARGET "$RST"
  awk -F, 'NR>1 {
      n[$2]++; tg[$2]=$5
      if ($3 ~ /PASS/) { p[$2]++; s[$2]+=$4; if (!($2 in b) || $4 < b[$2]) b[$2]=$4 }
    }
    function f(x) { return sprintf("%d:%02d", int(x/60), x%60) }
    END { for (t in n) printf "%-22s %6d %6d %7s %7s %7s\n", t, n[t], p[t]+0,
            (t in b) ? f(b[t]) : "-", (p[t] ? f(int(s[t]/p[t])) : "-"), f(tg[t]) }' "$RESULTS_FILE" | sort
}

preflight() {
  command -v kubectl >/dev/null 2>&1 || die "kubectl not found in PATH"
  kubectl get namespaces --request-timeout=8s >/dev/null 2>&1 \
    || die "cannot reach the cluster (context: $(kubectl config current-context 2>/dev/null)) — run --setup-kind or check KUBECONFIG"
  [[ "$(kubectl auth can-i '*' '*' -A 2>/dev/null)" == yes ]] \
    || warn "the current user is not cluster-admin — some setups may fail"
}

confirm_cluster() {
  local a
  [[ "${ASSUME_YES:-0}" == 1 ]] && return 0
  printf 'Practice resources (namespaces, a PV, a node label; contexts k8s nk8s dk8s sk8s if missing) will be created on\n  context %s%s%s  server %s\nContinue? [Y/n] ' \
    "$BLD" "$(kubectl config current-context 2>/dev/null)" "$RST" "$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}' 2>/dev/null)"
  read -r a; [[ -z "$a" || "$a" == [yY]* ]] || exit 0
}

# A new session always starts from an empty work folder (attaching keeps it).
# Guard: only a folder that is clearly the trainer's is emptied, never $HOME or /.
wipe_workdir() {
  local d real home
  d="${WORKDIR%/}"
  [[ -n "$d" && -d "$d" ]] || { mkdir -p "$WORKDIR"; : > "$WORKDIR/.ckad-trainer-workdir"; return 0; }
  real="$(cd "$d" && pwd -P)"; home="$(cd "$HOME" 2>/dev/null && pwd -P)"
  if [[ "$real" == / || "$real" == "$home" || ( "$(basename "$real")" != ckad-exam-work && ! -e "$real/.ckad-trainer-workdir" ) ]]; then
    printf '! not emptying %s (not a trainer work folder) — old files may remain\n' "$WORKDIR" >&2
    return 0
  fi
  case "$PWD/" in "$real"/*) cd "$HOME" || cd / ;; esac
  local e me; me="$(cd "$(dirname "$SCRIPT_PATH")" && pwd -P)/$(basename "$SCRIPT_PATH")"
  for e in "$real"/* "$real"/.[!.]* "$real"/..?*; do
    [[ -e "$e" || -L "$e" ]] || continue
    [[ "$me" == "$e" || "$me" == "$e"/* ]] && continue     # never delete the trainer itself
    rm -rf -- "$e" 2>/dev/null
  done
  : > "$real/.ckad-trainer-workdir"
  echo "Work folder emptied: $WORKDIR"
}

cleanup_all() {
  local a obj
  if [[ "${ASSUME_YES:-0}" != 1 ]]; then
    printf 'Delete trainer namespaces, default-namespace task objects, PVs and work files in %s? [y/N] ' "$WORKDIR"
    read -r a; [[ "$a" == [yY]* ]] || return 0
  fi
  tm kill-session -t "$TMUX_SESSION" 2>/dev/null
  tmux kill-session -t "$TMUX_SESSION" 2>/dev/null    # session left on the default server by older versions
  kubectl delete ns -l ckad-exam-trainer=true --wait=false 2>/dev/null
  for obj in pod/nginx-secret pod/nginx-configmap pod/probe-pod svc/probe-pod pod/counter pod/app1 pod/poller \
             deploy/nginxsvc svc/nginxsvc cm/haproxy-config cronjob/hello deploy/deployment-xyz cm/fluentd-config \
             cm/another-config secret/another-secret secret/app-secret; do
    kubectl delete "$obj" --ignore-not-found --wait=false 2>/dev/null
  done
  kubectl delete pod -l app=my-storage-app --ignore-not-found --wait=false 2>/dev/null
  # shellcheck disable=SC2033  # (the kubectl() stub exists only inside ckx_labels)
  kubectl get pods -o name 2>/dev/null | grep '/node-debugger-' | xargs -r kubectl delete --wait=false 2>/dev/null
  kubectl delete pvc task-pv-claim --ignore-not-found --wait=false 2>/dev/null
  kubectl delete pv task-pv-volume drill-pv-volume maple-pv --ignore-not-found --wait=false 2>/dev/null
  # Killer.sh questions: default-namespace Pods, StorageClass, our IngressClass, A11 containers
  kubectl delete pod pod1 pod6 --ignore-not-found --wait=false 2>/dev/null
  kubectl delete storageclass moon-retain --ignore-not-found 2>/dev/null
  kubectl delete ingressclass -l ckad-exam-trainer=true --ignore-not-found 2>/dev/null
  local t; t="$(ctool)"
  if [[ -n "$t" ]]; then
    "$t" rm -f sun-cipher ckad-trainer-registry >/dev/null 2>&1
    "$t" rmi -f localhost:5000/sun-cipher:v1 ckad.local/moon-image:v1 >/dev/null 2>&1
  fi
  kubectl label nodes --all nodeName- >/dev/null 2>&1
  # imperative practice: cluster-scoped objects named after the task namespace
  delete_ns_prefixed p-ns-create; delete_ns_prefixed p-clusterrole; delete_ns_prefixed p-priorityclass
  rm -rf "$STATE_DIR" "$EXAM_DIR" "$EXAM_HOME/spicy-pikachu" "$EXAM_HOME/prompt" "$EXAM_HOME/credible-mite" \
         "$EXAM_HOME/human-stork" "$EXAM_HOME/broker-deployment.yaml" \
         "$WORKDIR/app.properties" "$WORKDIR/app.env" "$WORKDIR/tls.crt" "$WORKDIR/tls.key"
  if [[ "${1:-}" == --wait ]]; then
    # before a fresh start: namespaces must be gone, not just Terminating
    local i
    printf 'Waiting for namespaces to finish deleting'
    for ((i = 0; i < 120; i++)); do
      [[ -z "$(kubectl get ns -l ckad-exam-trainer=true -o name 2>/dev/null)" ]] && break
      printf '.'; sleep 2
    done
    echo
  fi
  echo "${GRN}Done.${RST} (results in $RESULTS_FILE are kept)"
}

usage() { awk 'NR >= 3 && /^set -o pipefail/ { exit } NR >= 3' "$SCRIPT_PATH" | sed -e '$d' -e 's/^# \{0,1\}//'; }

# Two separate sets that are never mixed in one session:
#   exam     = every exam-style question, from four sources:
#                pdf    = CKAD exam PDF scenarios   q01-q33
#                drills = CKAD exam PDF drills      d01-d15
#                a / b  = Killer.sh CKAD Simulator A / B 2026   ka01-ka17 / kb01-kb17
#              (any mix of them, optionally in exam mode)
#   practice = imperative kubectl tasks p_*  (auto-check on, no exam mode)
SET="${CKAD_SET:-exam}"
SEL=()
FROM=""             # exam sources for -r / -c / -a; empty = each selector's default
SESSION_TITLE=""
ALL_SOURCES="pdf drills a b"
src_of() { case "$1" in p_*) echo practice ;; q*) echo pdf ;; d*) echo drills ;; ka*) echo a ;; kb*) echo b ;; esac; }
src_name() {
  case "$1" in
    pdf) echo "CKAD exam PDF — scenarios" ;; drills) echo "CKAD exam PDF — drills" ;;
    a) echo "Killer.sh CKAD Simulator A 2026" ;; b) echo "Killer.sh CKAD Simulator B 2026" ;;
  esac
}
norm_sources() {   # "pdf,killer" -> "pdf a b"   (dies on an unknown name)
  local s x out=" "
  for s in ${1//,/ }; do
    case "$s" in
      pdf|scenarios|q)     s="pdf" ;;
      drills|drill|d)      s="drills" ;;
      a|A|killer-a|ka)     s="a" ;;
      b|B|killer-b|kb)     s="b" ;;
      killer|k|ab)         s="a b" ;;
      all)                 s="$ALL_SOURCES" ;;
      *) die "unknown source '$s' — use pdf, drills, a, b, killer or all" ;;
    esac
    for x in $s; do [[ "$out" == *" $x "* ]] || out+="$x "; done
  done
  out="${out# }"; printf '%s' "${out% }"
}
check_sources() {   # validate --from / menu input in the current shell (norm_sources runs in $(...))
  local s
  for s in ${1//,/ }; do
    case "$s" in
      pdf|scenarios|q|drills|drill|d|a|A|killer-a|ka|b|B|killer-b|kb|killer|k|ab|all) ;;
      *) warn "unknown source '$s' — use pdf, drills, a, b, killer or all"; return 1 ;;
    esac
  done
}
set_ids() {
  local id
  for id in "${TASK_IDS[@]}"; do
    if [[ "$SET" == practice ]]; then is_practice_id "$id" && echo "$id"
    else is_practice_id "$id" || echo "$id"; fi
  done
}
pool_ids() {   # sources [CAT,CAT] -> exam question ids, in registry order
  local id s c ok
  for id in "${TASK_IDS[@]}"; do
    case "$id" in p_*) continue ;; q*) s=pdf ;; d*) s=drills ;; ka*) s=a ;; kb*) s=b ;; *) continue ;; esac
    [[ " $1 " == *" $s "* ]] || continue
    if [[ -n "${2:-}" ]]; then
      ok=0; for c in ${2//,/ }; do [[ "${T_CAT[$id]}" == "$c" ]] && ok=1; done
      (( ok )) || continue
    fi
    echo "$id"
  done
}
set_categories() {
  local id
  if [[ "$SET" == practice ]]; then set_ids; else pool_ids "${FROM:-$ALL_SOURCES}"; fi \
    | while IFS= read -r id; do echo "${T_CAT[$id]}"; done | awk '!seen[$0]++'
}
category_counts() {   # sources -> "deployments(21) config(16) ..."
  local id
  pool_ids "$1" | while IFS= read -r id; do echo "${T_CAT[$id]}"; done \
    | sort | uniq -c | sort -k1,1nr -k2,2 | awk '{printf "%s(%d) ", $2, $1}'
}
shuffle_lines() { awk -v s="$RANDOM" 'BEGIN{srand(s)} {print rand() "\t" $0}' | sort -n | cut -f2; }
fill_sel() { local x; SEL=(); while IFS= read -r x; do [[ -n "$x" ]] && SEL+=("$x"); done; }

select_random() {   # exam: N random from FROM (default: the PDF scenarios); practice: N random tasks
  if [[ "$SET" == practice ]]; then fill_sel < <(set_ids | shuffle_lines | head -n "$1")
  else fill_sel < <(pool_ids "${FROM:-pdf}" | shuffle_lines | head -n "$1"); fi
}
select_all() {
  if [[ "$SET" == practice ]]; then fill_sel < <(set_ids)
  else fill_sel < <(pool_ids "${FROM:-$ALL_SOURCES}"); fi
}
select_prefix()   { local id; SEL=(); for id in "${TASK_IDS[@]}"; do [[ "$id" == "$1"* ]] && SEL+=("$id"); done; }
select_category() {   # CAT[,CAT]; exam: from FROM (default: all sources). Old names like drill-storage still work.
  local cats="$1" src="${FROM:-$ALL_SOURCES}" id c ok
  if [[ "$SET" == practice ]]; then
    SEL=()
    while IFS= read -r id; do
      ok=0; for c in ${cats//,/ }; do [[ "${T_CAT[$id]}" == "$c" ]] && ok=1; done
      (( ok )) && SEL+=("$id")
    done < <(set_ids)
  else
    if [[ "$cats" == drill-* ]]; then
      src="drills"; cats="${cats#drill-}"; [[ "$cats" == deploy ]] && cats=deployments
    fi
    fill_sel < <(pool_ids "$src" "$cats")
  fi
  (( ${#SEL[@]} )) || die "no $SET questions in category '$1' (have: $(set_categories | tr '\n' ' '))"
}
select_killer() {   # a|b — the whole simulator, in its order, with the simulator's 120 minutes
  local s; s="$(norm_sources "$1")"
  [[ "$s" == a || "$s" == b ]] || die "--killer needs a or b"
  SET=exam; fill_sel < <(pool_ids "$s")
  SESSION_TITLE="Killer.sh Simulator $(printf '%s' "$s" | tr '[:lower:]' '[:upper:]')"
  [[ -n "$EXAM_MINUTES" ]] || EXAM_MINUTES=120
}
select_ids() {   # also decides the set; exam and practice ids can't be mixed
  local id p=0 e=0; SEL=()
  for id in ${1//,/ }; do
    if ! has_task "$id" && has_task "p_$id"; then id="p_$id"; fi     # 'pod_run' -> 'p_pod_run'
    has_task "$id" || die "unknown task '$id' (see -l)"
    if is_practice_id "$id"; then p=1; else e=1; fi
    SEL+=("$id")
  done
  (( p && e )) && die "practice tasks (p_*) and exam questions (q*, d*, ka*, kb*) can't be mixed in one session"
  if (( p )); then SET=practice; else SET=exam; fi
}

list_tasks() {   # [all|exam|killer|practice]
  local want="${1:-all}" s id n sections=()
  case "$want" in
    exam) sections=(pdf drills a b) ;;
    killer) sections=(a b) ;;
    practice) sections=(practice) ;;
    *) sections=(pdf drills a b practice) ;;
  esac
  for s in "${sections[@]}"; do
    n=0
    if [[ $s == practice ]]; then
      printf '\n%sIMPERATIVE PRACTICE%s — fast kubectl tasks, auto-checked (--practice)\n' "$BLD$CYN" "$RST"
      printf '%s%-22s %-12s %6s  %s%s\n' "$BLD" ID CATEGORY TARGET TITLE "$RST"
      while IFS= read -r id; do
        n=$((n + 1))
        printf '%-22s %-12s %6s  %s\n' "$id" "${T_CAT[$id]}" "$(fmt_time "${T_TGT[$id]}")" "${T_TITLE[$id]}"
      done < <(SET=practice set_ids)
    else
      printf '\n%s%s%s  (source: %s)\n' "$BLD$CYN" "$(src_name "$s")" "$RST" "$s"
      printf '%s%-5s %-16s %-5s %6s  %-52s %s%s\n' "$BLD" ID CATEGORY CTX TARGET TITLE "$([[ $s == pdf || $s == drills ]] && echo 'PDF SOURCE')" "$RST"
      while IFS= read -r id; do
        n=$((n + 1))
        printf '%-5s %-16s %-5s %6s  %-52s %s%s%s\n' "$id" "${T_CAT[$id]}" "${T_CTX[$id]}" "$(fmt_time "${T_TGT[$id]}")" \
          "${T_TITLE[$id]:0:52}" "$DIM" "$([[ $s == pdf || $s == drills ]] && echo "${T_SRC[$id]}")" "$RST"
      done < <(pool_ids "$s")
    fi
    printf '%s%d %s%s\n' "$DIM" "$n" "$([[ $s == practice ]] && echo tasks || echo questions)" "$RST"
  done
  if [[ "$want" != practice ]]; then
    printf '\n%sCategories%s (exam questions, all sources): %s\n' "$BLD" "$RST" "$(category_counts "$ALL_SOURCES")"
  fi
}

menu() {   # top level: pick the mode (never mixed), then its own menu
  local c n_ex n_pr
  n_ex="$(SET=exam set_ids | wc -l | tr -d ' ')"; n_pr="$(SET=practice set_ids | wc -l | tr -d ' ')"
  while :; do
    cat <<EOF

${BLD}${CYN}CKAD trainer v${VERSION}${RST}   layout: ${YLW}${LAYOUT}${RST} (now: $(resolve_layout))
  1) Exam trainer          ${n_ex} questions: CKAD exam PDF (33 + 15 drills)
                           + Killer.sh 2026 Simulators A and B (17 + 17)
                           custom mixed tests, category practice, exam mode
  2) Imperative practice   ${n_pr} fast kubectl tasks, checked after every command
  9) Switch layout    s) Stats
  k) Set up Kind cluster    t) Termux setup
  x) Cleanup          q) Quit
EOF
    read -r -p "> " c || exit 0
    case "$c" in
      1) SET=exam;     exam_menu     && return ;;
      2) SET=practice; practice_menu && return ;;
      9) case "$LAYOUT" in auto) LAYOUT=top-bottom ;; top-bottom) LAYOUT="left-right" ;; *) LAYOUT=auto ;; esac ;;
      s) show_stats ;;
      k) setup_kind_cluster ;;
      t) termux_setup ;;
      x) preflight; cleanup_all ;;
      q|Q) exit 0 ;;
    esac
  done
}

exam_menu() {   # returns 0 with SEL filled, 1 to go back
  local c a
  while :; do
    cat <<EOF

${BLD}${CYN}Exam trainer${RST}   exam mode: ${YLW}$([[ $EXAM_MODE == 1 ]] && echo on || echo off)${RST}
 CKAD exam PDF
  1) Random PDF scenarios
  2) All 33 PDF scenarios
  3) All 15 PDF drills
 Killer.sh CKAD Simulator 2026
  4) Simulator A / Simulator B ...
 Mix and match
  5) Custom test: sources, categories, number, time
  6) Category practice across all sources
  7) Pick questions by id (q01,d07,ka03,kb12)
  l) List   e) Exam mode on/off   b) Back   q) Quit
EOF
    read -r -p "> " c || exit 0
    case "$c" in
      1) read -r -p "How many? [16] " a; [[ "$a" =~ ^[0-9]+$ ]] || a=16; FROM=pdf; select_random "$a"; return 0 ;;
      2) select_prefix q; return 0 ;;
      3) select_prefix d; return 0 ;;
      4) killer_menu && return 0 ;;
      5) custom_menu && return 0 ;;
      6) category_menu "$ALL_SOURCES" && return 0 ;;
      7) read -r -p "Question ids (comma separated): " a; select_ids "$a"
         [[ "$SET" == exam ]] || die "those are practice tasks — choose Imperative practice"; return 0 ;;
      l|L) list_tasks exam ;;
      e|E|8) if [[ $EXAM_MODE == 1 ]]; then EXAM_MODE=0; else EXAM_MODE=1; fi ;;
      b|B) return 1 ;;
      q|Q) exit 0 ;;
    esac
  done
}

killer_menu() {   # returns 0 with SEL filled, 1 to go back
  local c a
  while :; do
    cat <<EOF

${BLD}${CYN}Killer.sh CKAD Simulator 2026${RST}   17 questions per simulator
  1) Simulator A — exam: in order, 120 min, no hints, graded at the end
  2) Simulator A — practice: in order, with check / hint / solution
  3) Simulator B — exam
  4) Simulator B — practice
  5) Random questions from A + B
  6) Category practice in A + B
  l) List A and B   b) Back   q) Quit
EOF
    read -r -p "> " c || exit 0
    case "$c" in
      1) EXAM_MODE=1; select_killer a; return 0 ;;
      2) EXAM_MODE=0; select_killer a; return 0 ;;
      3) EXAM_MODE=1; select_killer b; return 0 ;;
      4) EXAM_MODE=0; select_killer b; return 0 ;;
      5) read -r -p "How many? [17] " a; [[ "$a" =~ ^[0-9]+$ ]] || a=17
         FROM="a b"; select_random "$a"; SESSION_TITLE="Killer.sh A+B random"; return 0 ;;
      6) category_menu "a b" && return 0 ;;
      l|L) list_tasks killer ;;
      b|B) return 1 ;;
      q|Q) exit 0 ;;
    esac
  done
}

category_menu() {   # sources — returns 0 with SEL filled, 1 if nothing chosen
  local a o src="$1" pool
  printf '\nCategories in %s:\n  %s\n' "$src" "$(category_counts "$src")"
  read -r -p "Category (several: comma separated, empty = back): " a
  [[ -n "$a" ]] || return 1
  pool="$(pool_ids "$src" "$a")"
  [[ -n "$pool" ]] || { warn "no questions in '$a'"; return 1; }
  read -r -p "Order: i = in order, r = random [i]: " o
  if [[ "$o" == [rR]* ]]; then fill_sel < <(shuffle_lines <<< "$pool"); else fill_sel <<< "$pool"; fi
  SESSION_TITLE="Category: $a"
}

custom_menu() {   # a test mixed from any sources — returns 0 with SEL filled
  local a src cats n max order pool def
  cat <<EOF

${BLD}${CYN}Custom test${RST}
  Sources:  pdf = CKAD PDF scenarios (33)      drills = CKAD PDF drills (15)
            a   = Killer.sh Simulator A (17)   b      = Killer.sh Simulator B (17)
EOF
  read -r -p "Sources, comma separated [pdf,a,b]: " a
  check_sources "${a:-pdf,a,b}" || return 1
  src="$(norm_sources "${a:-pdf,a,b}")"
  printf 'Categories in these sources:\n  %s\n' "$(category_counts "$src")"
  read -r -p "Categories, comma separated [all]: " cats
  [[ "$cats" == all ]] && cats=""
  pool="$(pool_ids "$src" "$cats")"
  max="$(grep -c . <<< "$pool")"
  (( max > 0 )) || { warn "no questions match"; return 1; }
  def=$(( max < 16 ? max : 16 ))
  read -r -p "$max questions match. How many? [$def]: " n
  [[ "$n" =~ ^[0-9]+$ ]] && (( n > 0 )) || n=$def
  (( n > max )) && n=$max
  read -r -p "Order: r = random, i = in source order (q, d, ka, kb) [r]: " order
  read -r -p "Exam conditions (no check/hint/solution, graded at the end)? [y/N]: " a
  if [[ "$a" == [yY]* ]]; then EXAM_MODE=1; else EXAM_MODE=0; fi
  read -r -p "Time limit in minutes [auto: sum of the targets, at most 120]: " a
  [[ "$a" =~ ^[0-9]+$ ]] && (( a > 0 )) && EXAM_MINUTES="$a"
  # pick n at random from all matching sources; 'in order' then keeps the source order
  local pick; pick="$(shuffle_lines <<< "$pool" | head -n "$n")"
  if [[ "$order" == [iI]* ]]; then fill_sel < <(grep -Fx -f <(printf '%s\n' "$pick") <<< "$pool")
  else fill_sel <<< "$pick"; fi
  SESSION_TITLE="Custom test"
}

practice_menu() {   # returns 0 with SEL filled, 1 to go back
  local c a
  EXAM_MODE=0
  while :; do
    cat <<EOF

${BLD}${CYN}Imperative practice${RST}   (auto-check after each command; 'auto' toggles it)
  1) Random tasks                 4) Pick tasks (pod_run,dep_scale)
  2) All tasks in order           5) List tasks
  3) One category                 b) Back    q) Quit
EOF
    read -r -p "> " c || exit 0
    case "$c" in
      1) read -r -p "How many? [10] " a; [[ "$a" =~ ^[0-9]+$ ]] || a=10; select_random "$a"; return 0 ;;
      2) select_all; return 0 ;;
      3) echo "Categories: $(set_categories | tr '\n' ' ')"; read -r -p "Category: " a; select_category "$a"; return 0 ;;
      4) read -r -p "Task ids (comma separated): " a; select_ids "$a"
         [[ "$SET" == practice ]] || die "those are exam questions — choose Exam trainer"; return 0 ;;
      5) list_tasks practice ;;
      b|B) SET=exam; return 1 ;;
      q|Q) exit 0 ;;
    esac
  done
}

###############################################################################
#                 CK-X SIMULATOR LABS   (github.com/sailor-sh/CK-X)
#  --export-ckx DIR writes the questions as CK-X labs: config.json,
#  assessment.json, answers.md and setup / validation scripts (the layout of
#  docs/how-to-add-new-labs.md). The labs carry a copy of this script in
#  scripts/lib/ and run it as a library on the CK-X jumphost, so setup and
#  checks are exactly the code used here.
#  One CK-X verification step = one top-level statement of v_<id> that runs
#  checks (a loop or an if/else counts as one step), so partial credit works.
###############################################################################
CKX_CONFLICTS="q02:q27 q03:q24"   # same object names: never in the same lab
CKX_HOST="ckad9999"               # CK-X jumphost (the UI shows: ssh ckad9999)
CKX_SEED=2026                     # random mixes are reproducible (--seed N)
CKX_MIX_SIZE=17                   # questions per mixed lab (--mix-size N|all)
CKX_REC=""; CKX_VFN=""; CKX_TABLE=""; CKX_EVAL=""

ckx_conflict() {
  local p
  for p in $CKX_CONFLICTS; do [[ "$p" == "$1:$2" || "$p" == "$2:$1" ]] && return 0; done
  return 1
}

# all functions that call ok/bad, directly or through other functions
ckx_check_fns() {
  declare -f | awk '
    /^[A-Za-z_][A-Za-z0-9_:.-]* \(\) *$/ { name = $1; body[name] = ""; next }
    name != "" { body[name] = body[name] "\n" $0; if ($0 ~ /^}/) name = "" }
    END {
      s["ok"] = 1; s["bad"] = 1; changed = 1
      while (changed) {
        changed = 0; alt = ""
        for (f in s) alt = alt (alt == "" ? "" : "|") f
        re = "(^|\n|[;&|({!]|then|else|do)[ \t]*(" alt ")([ \t;)\n]|$)"
        for (f in body) if (!(f in s) && body[f] ~ re) { s[f] = 1; changed = 1 }
      }
      for (f in s) print f
    }'
}

# step table, one row per CK-X step:  <task id> <step k> <first line> <last line>
# (lines of v_<id> in this file; a check counts for the step whose lines ran it)
ckx_group_table() {
  local fns
  fns="$(ckx_check_fns | tr '\n' ' ')"
  awk -v fns="$fns" '
    BEGIN {
      n = split(fns, a, " "); alt = "expect_[a-z_]+"
      for (i = 1; i <= n; i++) if (a[i] != "") alt = alt "|" a[i]
      RE = "(^|[;&|({!]|then|else|do)[ \t]*(" alt ")([ \t;)]|$)"
    }
    function flush() { if (gs && gchk) { k++; print id, k, gs, ge }; gs = 0; gchk = 0 }
    /^v_[a-z0-9_]+\(\) \{.*\}[ \t]*$/ {
      id = $0; sub(/^v_/, "", id); sub(/\(\).*/, "", id)
      b = $0; sub(/^[^{]*\{/, "", b); if (b ~ RE) print id, 1, NR, NR
      next
    }
    /^v_[a-z0-9_]+\(\) \{[ \t]*$/ { id = $0; sub(/^v_/, "", id); sub(/\(\).*/, "", id); inf = 1; k = 0; gs = 0; gchk = 0; cont = 0; next }
    inf && /^}/ { flush(); inf = 0; next }
    inf {
      line = $0
      if (line ~ /^[ \t]*(#.*)?$/) next
      t = line; sub(/^[ \t]+/, "", t)
      if (line ~ /^  [^ \t]/ && !cont && t !~ /^(else|elif|fi|done|esac|then|do|;;|\}|\)|\|\||&&|\|)([ \t;]|$)/) { flush(); gs = NR }
      if (!gs) gs = NR
      ge = NR
      if (line ~ RE) gchk = 1
      cont = (line ~ /(\\|\||&&)[ \t]*$/)
    }' "$SCRIPT_PATH"
}

# while CK-X runs a check, ok/bad also append "status<TAB>line<TAB>message" to
# $CKX_REC — the line of v_<id> that led to the check decides its step
ckx_rec() {   # 1|0 message...
  local st="$1" i line=0
  shift
  for ((i = 2; i < ${#FUNCNAME[@]}; i++)); do
    if [[ "${FUNCNAME[$i]}" == "$CKX_VFN" ]]; then line="${BASH_LINENO[$((i - 1))]}"; break; fi
  done
  printf '%s\t%s\t%s\n' "$st" "$line" "$(printf '%s' "$*" | tr '\t\n' '  ')" >> "$CKX_REC"
}
ckx_hook_checks() {
  ok()  { ckx_rec 1 "$*"; _OKS=$((_OKS + 1)); }
  bad() { ckx_rec 0 "$*"; _FAILED=1; _BADS=$((_BADS + 1)); }
}

# check message -> step description ("image: expected 'x', got ''" -> "image = 'x'")
ckx_desc() {
  sed -E -e $'s/\x1b\\[[0-9;]*m//g' -e 's/, got .*$//' -e 's/: expected to contain (.*)$/ contains \1/' \
         -e 's/: expected (.*)$/ = \1/' -e 's/ is not set$/ is set/' -e 's/ is missing or empty$/ exists and is not empty/' \
         -e "s/ = ''\$/ is empty/" -e 's/[[:space:]]+/ /g' | cut -c1-150
}

# step descriptions: run v_<id> against an empty stub cluster and keep the first
# message of every step; prints "k<TAB>description"  (needs $CKX_TABLE)
ckx_labels() {   # id
  local id="$1" rec k s e st line msg r
  local -A D=() B=() N=()
  rec="$(mktemp)"
  (
    export KUBECONFIG=/dev/null          # a stray real kubectl can't reach any cluster
    CKX_REC="$rec"; CKX_VFN="v_$id"; ckx_hook_checks
    kubectl() { return 0; }; helm() { return 1; }; docker() { return 1; }; podman() { return 1; }
    curl() { return 1; }; wget() { return 1; }; sleep() { :; }; timeout() { shift; "$@"; }
    expect_exists() { ok "$2 exists in namespace $1"; }
    expect_exists_cluster() { ok "$1 exists"; }
    expect_file() { if [[ -n "${2:-}" ]]; then ok "$1 contains '$2'"; else ok "$1 exists and is not empty"; fi; }
    expect_svc_selects() { ok "Service $2 selects the Pods of $3"; }
    expect_ready() { ok "$2 has all replicas ready"; }
    expect_running() { ok "$2 is Running"; }
    _FAILED=0; task_env "$id"; "v_$id"
  ) >/dev/null 2>&1
  while IFS=$'\t' read -r st line msg; do
    while read -r r k s e; do
      [[ "$r" == "$id" ]] || continue
      (( line >= s && line <= e )) && N[$k]=$(( ${N[$k]:-0} + 1 ))
      if (( line >= s && line <= e )) && [[ -z "${D[$k]:-}" ]]; then
        D[$k]="$(printf '%s' "$msg" | ckx_desc)"
        [[ "$st" == 0 && "$msg" != *": expected "* ]] && B[$k]=1   # a failure text, not a label
      fi
    done <<< "$CKX_TABLE"
  done < "$rec"
  rm -f -- "${rec:?}"
  while read -r r k s e; do
    [[ "$r" == "$id" ]] || continue
    msg="$(sed -n "${s},${e}p" "$SCRIPT_PATH" | grep -oE '# ckx: .*$' | head -1 | sed 's/^# ckx: //')"
    if [[ -n "$msg" ]]; then D[$k]="$msg"
    else
      # the empty cluster reached only the failure branch: the step's ok "..." text reads better
      msg="$(ckx_src_label "$s" "$e" 'ok')"
      [[ -n "$msg" && ( -z "${D[$k]:-}" || "${B[$k]:-0}" == 1 ) ]] && D[$k]="$msg"
      [[ -z "${D[$k]:-}" ]] && D[$k]="$(ckx_src_label "$s" "$e" 'ok|bad|expect_[a-z_]+')"
      [[ -z "${D[$k]:-}" ]] && D[$k]="part $k of the task"
      (( ${N[$k]:-0} > 1 )) && D[$k]+=" (+$(( N[$k] - 1 )) more)"
    fi
    printf '%s\t%s\n' "$k" "${D[$k]}"
  done <<< "$CKX_TABLE"
}

ckx_src_label() {   # first-line last-line 'call regex' → its first "text", variables removed
  sed -n "$1,$2p" "$SCRIPT_PATH" | grep -oE "(^|[;&|({ ])($3) +\"[^\"]+\"" | head -1 |
    sed -E -e 's/^[^"]*"//' -e 's/"$//' -e 's/\$\{[^}]*\}//g' -e 's/\$\([^)]*\)//g' -e 's/\$[A-Za-z_][A-Za-z0-9_]*//g' \
           -e 's/\( *\)//g' -e "s/'' *//g" -e 's/ +([,.:;)])/\1/g' -e 's/[[:space:]]+/ /g' -e 's/^ //' -e 's/[ :,(]+$//' | ckx_desc
}

ckx_json() {   # JSON string
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\t'/    }"; s="${s//$'\r'/}"; s="${s//$'\n'/\\n}"
  s="$(printf '%s' "$s" | tr -d '\000-\010\013\014\016-\037')"
  printf '"%s"' "$s"
}
# question text for the CK-X UI: it is inserted as HTML, `x` is highlighted,
# *x* would become italics and leading spaces would collapse
ckx_html() {
  sed -E -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/\*/\&#42;/g' -e "s/'([^' \`]+)'/\`\\1\`/g" |
    awk '{ lead = ""
           if (match($0, /^ +/)) { for (i = 0; i < RLENGTH; i++) lead = lead "\\&nbsp;"; $0 = substr($0, RLENGTH + 1) }
           gsub(/  /, " \\&nbsp;"); gsub(/\\&/, "\\&", lead); print lead $0 }'
}
ckx_question() {   # id → plain question text
  task_env "$1"
  "q_$1" 2>/dev/null | sed -E $'s/\x1b\\[[0-9;]*m//g' |
    if [[ -n "${CKX_KILLER_LAYOUT:-}" ]]; then grep -vE '^[[:space:]]*\(simulator: /opt/course/[^)]*\)[[:space:]]*$'; else cat; fi
}
ckx_ns() {   # id first-line last-line → the namespace the checks look at
  local t
  t="$(sed -n "$2,$3p" "$SCRIPT_PATH" |
       grep -oE '(expect_exists|expect_running|expect_ready|expect_svc_selects|jp|gt|cjp|cjpd|lbl|tlbl|exists_ns) +("\$NS"|\$NS|[a-z0-9][a-z0-9-]*) ' |
       head -1 | awk '{print $2}')"
  case "$t" in '"$NS"'|'$NS') printf '%s' "$NS" ;; '') printf default ;; *) printf '%s' "$t" ;; esac
}

# --- jumphost side -------------------------------------------------------------
# scripts/lib/ckx-run.sh sources this file with CKAD_LIB_ONLY=1 and calls these.
ckx_eval() {   # id → $CKX_EVAL/<id>.res; cached 2 min because CK-X runs the steps one by one
  local id="$1" f="$CKX_EVAL/$1.res"
  mkdir -p "$CKX_EVAL"
  if [[ -s "$f.ts" ]] && (( $(now) - $(cat "$f.ts") < 120 )); then return 0; fi
  : > "$f"
  ( CKX_REC="$f"; CKX_VFN="v_$id"; ckx_hook_checks; _FAILED=0; task_env "$id"; "v_$id" ) > "$CKX_EVAL/$id.log" 2>&1
  now > "$f.ts"
}
ckx_step() {   # id k → exit 0 when step k of the question passes
  local id="$1" k="$2" r kk s e st line msg nk=0 maxran=0 bads=0
  local -a GS=() GE=(); local -A OKC=() BADC=()
  while read -r r kk s e; do
    [[ "$r" == "$id" ]] || continue
    GS[kk]=$s; GE[kk]=$e; nk=$kk
  done < "$CKX_LIB/groups.tsv"
  ckx_eval "$id"
  while IFS=$'\t' read -r st line msg; do
    [[ "$st" == 0 ]] && bads=$((bads + 1))
    for ((kk = 1; kk <= nk; kk++)); do
      if (( line >= GS[kk] && line <= GE[kk] )); then
        if [[ "$st" == 1 ]]; then OKC[$kk]=$(( ${OKC[$kk]:-0} + 1 )); else BADC[$kk]=$(( ${BADC[$kk]:-0} + 1 )); fi
        (( kk > maxran )) && maxran=$kk
        if [[ "$kk" == "$k" ]]; then printf '%s %s\n' "$([[ "$st" == 1 ]] && echo '✔' || echo '✘')" "$msg"; fi
        break
      fi
    done
  done < "$CKX_EVAL/$id.res"
  if (( nk == 0 )); then (( bads == 0 )); return; fi       # no step table: all checks at once
  (( ${BADC[$k]:-0} > 0 )) && return 1
  (( ${OKC[$k]:-0} > 0 )) && return 0
  # the step ran no check: skipped by a condition (fine), or cut off by an early
  # 'return' after a failed check (fail)
  (( maxran > k )) && return 0
  for ((kk = 1; kk < k; kk++)); do
    if (( ${BADC[$kk]:-0} > 0 )); then echo "✘ not checked: an earlier check of this question failed"; return 1; fi
  done
  return 0
}
ckx_setup() {   # id
  local id="$1"
  mkdir -p "$STATE_DIR" "$EXAM_DIR" "$DRILL_DIR" "$EXAM_HOME" "$CKX_EVAL"
  rm -f -- "${CKX_EVAL:?}/${id:?}.res" "${CKX_EVAL:?}/${id:?}.res.ts"
  run_setup "$id"
  echo "[ckad-trainer] $id prepared (log: $STATE_DIR/setup_$id.log)"
  return 0
}
ckx_runtime() {   # setup <id> | step <id> <k> | check <id>
  CKX_EVAL="$STATE_DIR/eval"
  case "${1:-}" in
    setup) ckx_setup "$2" ;;
    step)  ckx_step "$2" "$3" ;;
    check) run_verify "$2"; (( _FAILED == 0 )) ;;     # all checks, readable output (debugging)
    *) echo "usage: ckx-run.sh setup <id> | step <id> <k> | check <id>" >&2; return 2 ;;
  esac
}

# --- export side ----------------------------------------------------------------
# ckx_write_lab runs in a fresh bash with the lab's env.sh, like the jumphost.
ckx_write_lab() {   # dir "lab name" ids...
  local dir="$1" lname="$2"; shift 2
  local n=0 id k desc first last qtext ns v rows sep vsep
  CKX_TABLE="$(ckx_group_table)"
  mkdir -p "$dir/scripts/setup" "$dir/scripts/validation" "$dir/scripts/lib"
  cp "$SCRIPT_PATH" "$dir/scripts/lib/ckad-trainer.sh"
  cat > "$dir/scripts/lib/ckx-run.sh" <<'RUN'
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
RUN
  : > "$dir/scripts/lib/groups.tsv"
  for id in "$@"; do grep "^$id " <<< "$CKX_TABLE" >> "$dir/scripts/lib/groups.tsv"; done

  {
    printf '# %s — solutions\n\n' "$lname"
    printf 'Generated by ckad-trainer.sh v%s. Work on the jumphost (`ssh %s`); `k` is kubectl.\n' "$VERSION" "$CKX_HOST"
    printf 'Each question is scored in steps; every step checks one part of the task.\n\n'
  } > "$dir/answers.md"

  {
    printf '{\n  "questions": [\n'
    sep=""
    for id in "$@"; do
      n=$((n + 1))
      task_env "$id"
      printf '#!/bin/bash\n# Question %d — %s  (ckad-trainer task %s)\nexec bash "$(dirname "$0")/../lib/ckx-run.sh" setup %s\n' \
        "$n" "${T_TITLE[$id]}" "$id" "$id" > "$dir/scripts/setup/q${n}_setup.sh"
      rows="$(grep "^$id " <<< "$CKX_TABLE")"
      first="$(head -1 <<< "$rows" | awk '{print $3}')"; last="$(tail -1 <<< "$rows" | awk '{print $4}')"
      ns="$(ckx_ns "$id" "${first:-1}" "${last:-1}")"
      qtext="$(ckx_question "$id")"
      [[ -n "${T_SRC[$id]}" ]] && qtext+=$'\n\n'"Source: ${T_SRC[$id]} · trainer task $id"
      printf '%s    {\n      "id": "%d",\n      "namespace": %s,\n      "machineHostname": "%s",\n' "$sep" "$n" "$(ckx_json "$ns")" "$CKX_HOST"
      printf '      "question": %s,\n' "$(ckx_json "$(printf '%s\n' "$qtext" | ckx_html)")"
      printf '      "concepts": [%s, %s],\n      "verification": [\n' "$(ckx_json "${T_CAT[$id]}")" "$(ckx_json "$(src_of "$id")")"
      vsep=""
      if [[ -z "$rows" ]]; then
        printf '#!/bin/bash\nexec bash "$(dirname "$0")/../lib/ckx-run.sh" step %s 1\n' "$id" > "$dir/scripts/validation/q${n}_s1_${id}.sh"
        printf '        {"id": "1", "description": "all checks of the question pass", "verificationScriptFile": "q%d_s1_%s.sh", "expectedOutput": "0", "weightage": 1}\n' "$n" "$id"
      else
        while IFS=$'\t' read -r k desc; do
          v="q${n}_s${k}_${id}.sh"
          printf '#!/bin/bash\n# Question %d step %d: %s\nexec bash "$(dirname "$0")/../lib/ckx-run.sh" step %s %d\n' \
            "$n" "$k" "$desc" "$id" "$k" > "$dir/scripts/validation/$v"
          printf '%s        {"id": "%d", "description": %s, "verificationScriptFile": "%s", "expectedOutput": "0", "weightage": 1}' \
            "$vsep" "$k" "$(ckx_json "$desc")" "$v"
          vsep=$',\n'
        done < <(ckx_labels "$id")
        printf '\n'
      fi
      printf '      ]\n    }'
      sep=$',\n'

      {
        printf '## Question %d: %s\n\n' "$n" "${T_TITLE[$id]}"
        printf '_%s_ · category **%s** · trainer task `%s`\n\n' "${T_SRC[$id]:-ckad-trainer}" "${T_CAT[$id]}" "$id"
        printf '```text\n%s\n```\n\n' "$(ckx_question "$id")"
        printf '> **Hint:** %s\n\n' "${T_HINT[$id]}"
        printf '**Solution**\n\n```bash\n%s\n```\n\n' "$("s_$id" 2>/dev/null | sed -E $'s/\x1b\\[[0-9;]*m//g')"
      } >> "$dir/answers.md"
    done
    printf '\n  ]\n}\n'
  } > "$dir/assessment.json"
  chmod +x "$dir"/scripts/setup/*.sh "$dir"/scripts/validation/*.sh "$dir"/scripts/lib/*.sh
}

ckx_shuffle() {   # words → CKX_SH (no subshell: bash reseeds RANDOM in subshells)
  CKX_SH=("$@")
  local i j t
  for ((i = ${#CKX_SH[@]} - 1; i > 0; i--)); do
    j=$((RANDOM % (i + 1))); t="${CKX_SH[i]}"; CKX_SH[i]="${CKX_SH[j]}"; CKX_SH[j]="$t"
  done
}
ckx_mix() {   # n|all "ids A" "ids B" → CKX_PICK: half from each, random, no conflicting pair
  local n="$1" na nb id p clash from_a=0 from_b=0
  local -a ids_a ids_b
  CKX_PICK=()
  # shellcheck disable=SC2086
  ckx_shuffle $2; ids_a=("${CKX_SH[@]}")
  # shellcheck disable=SC2086
  ckx_shuffle $3; ids_b=("${CKX_SH[@]}")
  [[ "$n" == all ]] && n=$(( ${#ids_a[@]} + ${#ids_b[@]} ))
  (( n > ${#ids_a[@]} + ${#ids_b[@]} )) && n=$(( ${#ids_a[@]} + ${#ids_b[@]} ))
  na=$(( (n + 1) / 2 )); nb=$(( n - na ))
  if (( na > ${#ids_a[@]} )); then na=${#ids_a[@]}; nb=$(( n - na )); fi
  if (( nb > ${#ids_b[@]} )); then nb=${#ids_b[@]}; na=$(( n - nb )); fi
  for id in "${ids_a[@]}"; do
    (( from_a >= na )) && break
    clash=0; for p in "${CKX_PICK[@]}"; do ckx_conflict "$p" "$id" && clash=1; done
    (( clash )) || { CKX_PICK+=("$id"); from_a=$((from_a + 1)); }
  done
  for id in "${ids_b[@]}"; do
    (( from_b >= nb )) && break
    clash=0; for p in "${CKX_PICK[@]}"; do ckx_conflict "$p" "$id" && clash=1; done
    (( clash )) || { CKX_PICK+=("$id"); from_b=$((from_b + 1)); }
  done
  ckx_shuffle "${CKX_PICK[@]}"; CKX_PICK=("${CKX_SH[@]}")
}
ckx_minutes() {   # ids → exam length: the sum of the targets, 30..120 min in steps of 5
  local id sum=0 m
  for id in "$@"; do sum=$((sum + T_TGT[$id])); done
  m=$(( (sum + 299) / 300 * 5 )); (( m < 30 )) && m=30; (( m > 120 )) && m=120
  echo "$m"
}

CKX_ENTRIES=""
ckx_make_lab() {   # root number id layout difficulty minutes "name" "description" ids...
  local root="$1" num="$2" lid="$3" layout="$4" diff="$5" mins="$6" lname="$7" ldesc="$8"
  shift 8
  local rel="assets/exams/ckad/$num" dir warm
  dir="$root/facilitator/$rel"
  rm -rf -- "${root:?}/facilitator/assets/exams/ckad/${num:?}"
  mkdir -p "$dir/scripts/lib"
  cat > "$dir/config.json" <<JSON
{
  "lab": "$lid",
  "workerNodes": 1,
  "answers": "$rel/answers.md",
  "questions": "assessment.json",
  "totalMarks": 100,
  "lowScore": 40,
  "mediumScore": 60,
  "highScore": 90
}
JSON
  cat > "$dir/scripts/lib/env.sh" <<ENV
# paths of this lab on the CK-X jumphost (sourced by ckx-run.sh)
CKX_LAB=$lid
CKX_KILLER_LAYOUT=$layout
CKAD_WORKDIR=/home/candidate
CKAD_EXAM_DIR=/opt
CKAD_STATE_DIR=/var/tmp/ckad-trainer/$lid
CKAD_IMG_BUSYBOX=$IMG_BUSYBOX
CKAD_IMG_KUBECTL=$IMG_KUBECTL
CKAD_AUTO_CONTEXT=0
NO_COLOR=1
ENV
  # written by a fresh bash with the lab's environment, exactly as on the jumphost
  env -u CKAD_RESULTS -u CKAD_LAYOUT -u FORCE_COLOR bash -c \
    'set -a; . "$1"; set +a; CKAD_LIB_ONLY=1; . "$2"; shift 2; ckx_write_lab "$@"' \
    _ "$dir/scripts/lib/env.sh" "$SCRIPT_PATH" "$dir" "$lname" "$@" || return 1
  warm=$(( 120 + 10 * $# )); (( warm > 600 )) && warm=600
  CKX_ENTRIES+="${CKX_ENTRIES:+,}
  {
    \"id\": \"$lid\",
    \"assetPath\": \"$rel\",
    \"name\": $(ckx_json "$lname"),
    \"category\": \"CKAD\",
    \"description\": $(ckx_json "$ldesc"),
    \"warmUpTimeInSeconds\": $warm,
    \"difficulty\": \"$diff\",
    \"examDurationInMinutes\": $mins
  }"
  printf '  %-12s %-26s %2d questions %4d min\n' "ckad/$num" "$lid" "$#" "$mins"
}

ckx_merge_labs() {   # root — replace our entries (ids ckad-trainer-*) in labs.json
  local root="$1" labs ours done=0
  labs="$root/facilitator/assets/exams/labs.json"
  ours="$(mktemp)"
  printf '[%s\n]\n' "$CKX_ENTRIES" > "$ours"
  if [[ ! -f "$labs" ]]; then
    printf '{\n  "labs": [%s\n  ]\n}\n' "$CKX_ENTRIES" > "$labs"
    echo "labs.json: new file with the trainer labs only — add its entries to CK-X's labs.json"
    done=1
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$labs" "$ours" <<'PY' && done=1
import json, sys
labs_path, ours_path = sys.argv[1], sys.argv[2]
text = open(labs_path).read()
labs = json.loads(text)
ours = json.load(open(ours_path))
out = None
if "ckad-trainer-" not in text and labs.get("labs"):
    # first export: append before the closing ] so the file keeps its own formatting
    i = text.rstrip().rfind("]")          # the "labs" array closes last
    add = ",\n".join("\n".join("      " + l for l in json.dumps(e, indent=2).split("\n")) for e in ours)
    cand = text[:i].rstrip() + ",\n" + add + "\n    " + text[i:]
    try:
        if json.loads(cand)["labs"][-len(ours):] == ours: out = cand
    except ValueError:
        pass
if out is None:
    labs["labs"] = [l for l in labs.get("labs", []) if not str(l.get("id", "")).startswith("ckad-trainer-")] + ours
    out = json.dumps(labs, indent=2) + "\n"
open(labs_path, "w").write(out)
PY
  elif command -v jq >/dev/null 2>&1; then
    jq --slurpfile o "$ours" '.labs = ([.labs[] | select(.id | startswith("ckad-trainer-") | not)] + $o[0])' "$labs" > "$labs.tmp" \
      && mv "$labs.tmp" "$labs" && done=1
  fi
  if (( done )); then
    [[ -f "$labs" ]] && echo "labs.json: trainer labs added / replaced (the other labs are untouched)"
    rm -f -- "${ours:?}"
  else
    mv "$ours" "$root/labs-ckad-trainer.json"
    echo "labs.json NOT changed (needs python3 or jq): add the entries of $root/labs-ckad-trainer.json to it by hand"
    return 1
  fi
}

ckx_export() {   # root
  local root="$1" id
  local -a all_q=() pdf1=() pdf2=() drills=() ka=() kb=() pr=()
  [[ -n "$root" ]] || die "--export-ckx needs a directory (best: your CK-X checkout)"
  mkdir -p "$root" || die "cannot create $root"
  root="$(cd "$root" && pwd)"
  for id in "${TASK_IDS[@]}"; do
    case "$id" in
      q*)  all_q+=("$id"); if (( 10#${id#q} <= 17 )); then pdf1+=("$id"); else pdf2+=("$id"); fi ;;
      d*)  drills+=("$id") ;;
      ka*) ka+=("$id") ;;
      kb*) kb+=("$id") ;;
      p_*) pr+=("$id") ;;
    esac
  done
  if [[ -f "$root/facilitator/assets/exams/labs.json" ]]; then echo "Exporting CK-X labs into the CK-X checkout $root"
  else echo "Exporting CK-X labs to $root (not a CK-X checkout: copy its facilitator/ folder into yours)"; fi
  RANDOM=$CKX_SEED
  CKX_ENTRIES=""
  ckx_make_lab "$root" 101 ckad-trainer-pdf-1 "" Medium "$(ckx_minutes "${pdf1[@]}")" \
    "CKAD Exam PDF - Part 1 (Q1-Q17)" \
    "CKAD exam PDF scenarios 1-17 (ckad-trainer.sh): secrets, resources, CronJobs, probes, service accounts, rollouts, logs and more." \
    "${pdf1[@]}" || return 1
  ckx_make_lab "$root" 102 ckad-trainer-pdf-2 "" Medium "$(ckx_minutes "${pdf2[@]}")" \
    "CKAD Exam PDF - Part 2 (Q18-Q33)" \
    "CKAD exam PDF scenarios 18-33 (ckad-trainer.sh). Q24 and Q27 reuse the object names of Q3 and Q2, so the PDF is split into two labs." \
    "${pdf2[@]}" || return 1
  ckx_make_lab "$root" 103 ckad-trainer-drills "" Easy "$(ckx_minutes "${drills[@]}")" \
    "CKAD Exam PDF - Drills" \
    "15 drills built from the short questions of the CKAD exam PDF; answers go into files under /opt/drills." \
    "${drills[@]}" || return 1
  ckx_make_lab "$root" 104 ckad-trainer-killer-a single Hard 120 \
    "Killer.sh CKAD Simulator A 2026" \
    "All 17 questions of Killer.sh CKAD Simulator A 2026 in the original order, adapted to the CK-X cluster; answer files in /opt/course/N." \
    "${ka[@]}" || return 1
  ckx_make_lab "$root" 105 ckad-trainer-killer-b single Hard 120 \
    "Killer.sh CKAD Simulator B 2026" \
    "All 17 questions of Killer.sh CKAD Simulator B 2026 in the original order, adapted to the CK-X cluster; answer files in /opt/course/N." \
    "${kb[@]}" || return 1
  ckx_make_lab "$root" 106 ckad-trainer-imperative "" Easy "$(ckx_minutes "${pr[@]}")" \
    "CKAD Imperative Commands Speed Run" \
    "The 52 fast kubectl tasks of the imperative practice mode, each in its own namespace p-<task>: run, create, expose, set, scale, rollout, RBAC and more." \
    "${pr[@]}" || return 1
  ckx_mix "$CKX_MIX_SIZE" "${ka[*]}" "${kb[*]}"
  ckx_make_lab "$root" 107 ckad-trainer-mix-ab split Hard "$( (( ${#CKX_PICK[@]} <= 17 )) && echo 120 || ckx_minutes "${CKX_PICK[@]}")" \
    "Killer.sh A + B - random mix" \
    "${#CKX_PICK[@]} questions drawn at random from Killer.sh Simulators A and B (seed $CKX_SEED); answer files in /opt/course/aN and /opt/course/bN. Questions: ${CKX_PICK[*]}" \
    "${CKX_PICK[@]}" || return 1
  ckx_mix "$CKX_MIX_SIZE" "${all_q[*]}" "${ka[*]}"
  ckx_make_lab "$root" 108 ckad-trainer-mix-pdf-a single Hard "$( (( ${#CKX_PICK[@]} <= 17 )) && echo 120 || ckx_minutes "${CKX_PICK[@]}")" \
    "CKAD PDF + Killer.sh A - random mix" \
    "${#CKX_PICK[@]} questions drawn at random from the CKAD exam PDF and Killer.sh Simulator A (seed $CKX_SEED). Questions: ${CKX_PICK[*]}" \
    "${CKX_PICK[@]}" || return 1
  ckx_mix "$CKX_MIX_SIZE" "${all_q[*]}" "${kb[*]}"
  ckx_make_lab "$root" 109 ckad-trainer-mix-pdf-b single Hard "$( (( ${#CKX_PICK[@]} <= 17 )) && echo 120 || ckx_minutes "${CKX_PICK[@]}")" \
    "CKAD PDF + Killer.sh B - random mix" \
    "${#CKX_PICK[@]} questions drawn at random from the CKAD exam PDF and Killer.sh Simulator B (seed $CKX_SEED). Questions: ${CKX_PICK[*]}" \
    "${CKX_PICK[@]}" || return 1
  ckx_merge_labs "$root" || return 1
  cat <<EOF

Done. In the CK-X folder rebuild the facilitator so it serves the new labs:
  docker compose up -d --build facilitator
Other random mixes: export again with --seed N (questions per mix: --mix-size N|all).
EOF
}

ckx_cli() {   # DIR [--seed N] [--mix-size N|all]
  local root=""
  while (( $# )); do
    case "$1" in
      --seed)     [[ "${2:-}" =~ ^[0-9]+$ ]] || die "--seed needs a number"; CKX_SEED="$2"; shift ;;
      --mix-size) [[ "${2:-}" =~ ^([0-9]+|all)$ ]] || die "--mix-size needs a number or 'all'"; CKX_MIX_SIZE="$2"; shift ;;
      -*) die "unknown option for --export-ckx: $1" ;;
      *)  [[ -z "$root" ]] || die "--export-ckx takes one directory"; root="$1" ;;
    esac
    shift
  done
  ckx_export "$root"
}

main() {
  local no_tmux=0 sel_kind="" sel_arg="" want_practice=0
  case "${1:-}" in
    --pane-question) pane_question_loop; exit 0 ;;
    --internal)      shift; cmd_internal "$@"; exit $? ;;
    -h|--help)       usage; exit 0 ;;
    --version)       echo "ckad-trainer.sh v$VERSION"; exit 0 ;;
    -l|--list)       list_tasks; exit 0 ;;
    -s|--stats)      show_stats; exit 0 ;;
    --termux-setup)  termux_setup; exit 0 ;;
    --setup-kind)    setup_kind_cluster; exit 0 ;;
    --setup-contexts) setup_exam_contexts "${2:-}"; exit $? ;;
    --attach)        attach_existing; exit 0 ;;
    --export-ckx)    shift; ckx_cli "$@"; exit $? ;;
  esac

  while (( $# )); do
    case "$1" in
      --no-tmux) no_tmux=1 ;;
      --exam) EXAM_MODE=1 ;;
      -y|--yes) ASSUME_YES=1 ;;
      --cleanup) preflight; cleanup_all; exit 0 ;;
      --top-bottom|--portrait|-V) LAYOUT=top-bottom ;;
      --left-right|--landscape|-H) LAYOUT="left-right" ;;
      --layout)
        case "${2:-}" in
          auto|top-bottom|left-right) LAYOUT="$2" ;;
          tb|vertical|portrait) LAYOUT=top-bottom ;;
          lr|horizontal|landscape) LAYOUT="left-right" ;;
          *) die "--layout needs auto, top-bottom or left-right" ;;
        esac
        shift ;;
      -P|--practice) want_practice=1 ;;
      -K|--killer)   [[ -n "${2:-}" ]] || die "--killer needs a or b"; sel_kind=killer; sel_arg="$2"; shift ;;
      --from)        [[ -n "${2:-}" ]] || die "--from needs sources: pdf,drills,a,b,killer,all"; check_sources "$2" || exit 1; FROM="$(norm_sources "$2")"; shift ;;
      --minutes)     [[ "${2:-}" =~ ^[0-9]+$ ]] || die "--minutes needs a number"; EXAM_MINUTES="$2"; shift ;;
      # selections are applied after parsing, once the set (exam/practice) is known
      -r|--random)
        sel_kind=random
        if [[ "${2:-}" =~ ^[0-9]+$ ]]; then sel_arg="$2"; shift; else sel_arg=""; fi ;;
      -c|--category) [[ -n "${2:-}" ]] || die "-c needs a category"; sel_kind=category; sel_arg="$2"; shift ;;
      -t|--tasks)    [[ -n "${2:-}" ]] || die "-t needs task ids"; sel_kind=ids; sel_arg="$2"; shift ;;
      -a|--all)  sel_kind=all ;;
      -x|--exam-scenarios) sel_kind=prefix; sel_arg=q ;;
      -d|--drills) sel_kind=prefix; sel_arg=d ;;
      *) usage; exit 1 ;;
    esac
    shift
  done

  (( want_practice )) && SET=practice
  if (( want_practice )) && [[ -n "$FROM" || "$sel_kind" == killer ]]; then
    die "--from / --killer select exam questions; they can't be combined with --practice"
  fi
  case "$sel_kind" in
    killer)   select_killer "$sel_arg" ;;
    random)   select_random "${sel_arg:-$([[ $SET == practice ]] && echo 10 || echo 16)}" ;;
    category) select_category "$sel_arg" ;;
    all)      select_all ;;
    prefix)   [[ "$SET" == practice ]] && die "-x/-d select exam questions; they can't be combined with --practice"
              select_prefix "$sel_arg" ;;
    ids)      select_ids "$sel_arg"
              (( want_practice )) && [[ "$SET" != practice ]] && die "--practice was given but those are exam tasks" ;;
  esac
  if [[ "$SET" == practice && "$EXAM_MODE" == 1 ]]; then
    die "exam mode is for the exam scenarios; imperative practice has no exam mode (drop --exam or --practice)"
  fi

  # An earlier session (running, or left behind by a crash / an older version)?
  local a running=0 stale=0
  if command -v tmux >/dev/null 2>&1; then
    tm has-session -t "$TMUX_SESSION" 2>/dev/null && running=1
    tmux has-session -t "$TMUX_SESSION" 2>/dev/null && stale=1
  fi
  [[ -f "$STATE_DIR/active" ]] && (( ! running )) && stale=1
  if (( running )); then
    read -r -p "A trainer session is already running. Attach to it? [Y/n] " a
    if [[ -z "$a" || "$a" == [yY]* ]]; then
      attach_existing; exit 0
    fi
  fi
  if (( running || stale )); then
    read -r -p "Also clean up the cluster objects of the previous session (namespaces, PVs) before starting fresh? [Y/n] " a
    if [[ -z "$a" || "$a" == [yY]* ]]; then
      preflight
      ASSUME_YES=1 cleanup_all --wait
    else
      echo "Starting fresh without cluster cleanup (each task recreates its own scenario; the work folder is still emptied)."
      tm kill-session -t "$TMUX_SESSION" 2>/dev/null
      tmux kill-session -t "$TMUX_SESSION" 2>/dev/null
    fi
  fi

  if (( ${#SEL[@]} == 0 )); then
    # --practice / --exam alone open that mode's menu directly
    if (( want_practice )); then practice_menu || menu
    elif [[ "$EXAM_MODE" == 1 ]]; then exam_menu || menu
    else menu; fi
  fi
  (( ${#SEL[@]} )) || die "no tasks selected"
  [[ "$SET" == practice ]] && EXAM_MODE=0

  preflight
  confirm_cluster
  # a new session (not an attach) starts with an empty work folder
  tm kill-session -t "$TMUX_SESSION" 2>/dev/null
  wipe_workdir
  setup_exam_contexts || true      # k8s/nk8s/dk8s/sk8s as aliases of the current context
  if (( no_tmux )); then run_no_tmux "${SEL[@]}"; else launch_tmux_session "${SEL[@]}"; fi
}

# sourced as a library (CK-X labs): define everything, run nothing
[[ "${CKAD_LIB_ONLY:-0}" == 1 ]] || main "$@"
