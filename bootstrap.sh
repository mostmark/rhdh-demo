#!/usr/bin/env bash
# Bootstrap a Red Hat Developer Hub 2.1 demo environment on an OpenShift cluster.
#
#   ./bootstrap.sh                       # uses this repo on GitHub, branch main
#   REVISION=wip ./bootstrap.sh          # test a branch
#   DEMO_PASSWORD='…' ./bootstrap.sh     # proposes this demo password (Enter keeps it)
#
# What it does (idempotent, safe to re-run):
#   1. checks the oc login (cluster admin) and reads the apps domain
#   2. asks for the password all demo users share (Enter: generate one); without a
#      terminal it uses DEMO_PASSWORD or generates one; a re-run keeps the existing one
#   3. installs the OpenShift GitOps operator and waits for the openshift-gitops Argo CD;
#      enables the GitOps (and, after step 6, the Pipelines) OpenShift console plugins
#   4. configures that Argo CD: cluster-admin for its controller (it installs operators),
#      health checks for Applications (so sync waves wait), an 'rhdh' API account, and
#      Argo CD admin for the user running this script (OpenShift group cluster-admins);
#      makes the OpenShift console's logout also end the Keycloak session
#   5. creates namespaces and generates secrets in the cluster (never in Git)
#   6. applies the root Application; Argo CD installs everything else from this repo
#   7. lists the demo users and their roles
# The user running the script is also Developer Hub's RBAC super user (ADMIN_USER to
# override). Secrets are not printed, except a DEMO_PASSWORD you passed in.
set -euo pipefail

REPO_URL="${REPO_URL:-https://github.com/mostmark/rhdh-demo.git}"
REVISION="${REVISION:-main}"
GITOPS_CHANNEL="${GITOPS_CHANNEL:-gitops-1.22}"
WAIT_MINUTES="${WAIT_MINUTES:-45}"

say()  { printf '\n== %s\n' "$*"; }
info() { printf '   %s\n' "$*"; }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
rand() { openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c "${1:-32}"; }
# Enable an operator's OpenShift console plugin. Operators installed from the CLI or by
# Argo CD create the ConsolePlugin but, unlike the console's install dialog, don't enable
# it. Waits up to $2 seconds for the ConsolePlugin; adds it to the console's plugin list
# once (other enabled plugins stay).
enable_console_plugin() { # name [wait-seconds]
  local name="$1" waited=0
  until oc get consoleplugin "$name" >/dev/null 2>&1; do
    [ "$waited" -lt "${2:-0}" ] || { info "console plugin $name not found (yet); not enabled"; return 0; }
    sleep 10; waited=$((waited + 10))
  done
  local enabled; enabled="$(oc get console.operator.openshift.io cluster -o jsonpath='{.spec.plugins}')"
  case "$enabled" in *"\"$name\""*) info "console plugin $name already enabled"; return 0 ;; esac
  if [ -z "$enabled" ] || [ "$enabled" = "[]" ]; then
    oc patch console.operator.openshift.io cluster --type merge -p '{"spec":{"plugins":["'"$name"'"]}}' >/dev/null
  else
    oc patch console.operator.openshift.io cluster --type json -p '[{"op":"add","path":"/spec/plugins/-","value":"'"$name"'"}]' >/dev/null
  fi
  info "console plugin $name enabled"
}

for cmd in oc openssl; do command -v "$cmd" >/dev/null || die "$cmd is required"; done

# ---------------------------------------------------------------- 1. cluster
say "Cluster"
oc whoami >/dev/null 2>&1 || die "not logged in: run 'oc login' as a cluster admin first"
[ "$(oc auth can-i '*' '*' --all-namespaces)" = "yes" ] || die "$(oc whoami) is not cluster admin"
APPS_DOMAIN="$(oc get ingresses.config cluster -o jsonpath='{.spec.domain}')"
[ -n "$APPS_DOMAIN" ] || die "could not read the apps domain"
info "server:  $(oc whoami --show-server)"
info "apps:    $APPS_DOMAIN"
info "repo:    $REPO_URL @ $REVISION"
oc get keycloak keycloak -n keycloak >/dev/null 2>&1 \
  || die "Keycloak CR 'keycloak' in namespace 'keycloak' not found (this cluster type provides it)"
oc get secret keycloak-initial-admin -n keycloak >/dev/null 2>&1 \
  || die "Secret keycloak/keycloak-initial-admin not found"
# The cluster administrator: Argo CD admin and Developer Hub super user. A token login
# (system:..., kube:admin) has no Keycloak account; then the cluster type's user 'admin'.
WHOAMI="$(oc whoami)"
case "$WHOAMI" in system:*|kube:admin) ADMIN_USER="${ADMIN_USER:-admin}" ;; *) ADMIN_USER="${ADMIN_USER:-$WHOAMI}" ;; esac
info "admin:   $ADMIN_USER (Argo CD admin, Developer Hub super user)"

# ---------------------------------------------------------------- 2. demo password
say "Demo password (shared by all demo users)"
valid_pw() { case "$1" in *[[:space:]]*) return 1 ;; esac; [ "${#1}" -ge 8 ]; }
GENERATED_PW=0
if oc get secret demo-credentials -n keycloak >/dev/null 2>&1; then
  DEMO_PW="$(oc get secret demo-credentials -n keycloak -o jsonpath='{.data.DEMO_PASSWORD}' | base64 -d)"
  info "kept: this cluster already has one (Secret keycloak/demo-credentials)"
  GENERATED_PW=2
else
  DEMO_PW="${DEMO_PASSWORD:-}"
  [ -z "$DEMO_PW" ] || valid_pw "$DEMO_PW" || die "DEMO_PASSWORD must have at least 8 characters and no spaces"
  if [ -t 0 ]; then
    if [ -n "$DEMO_PW" ]; then
      info "DEMO_PASSWORD is set: $DEMO_PW"
      question="Press Enter to use it, or type another password: "
    else
      question="Type a password, or press Enter to generate one: "
    fi
    while :; do
      read -r -p "   $question" answer || { echo; answer=""; }   # end of input = Enter
      [ -z "$answer" ] && break
      if valid_pw "$answer"; then DEMO_PW="$answer"; break; fi
      info "at least 8 characters and no spaces, please"
    done
  elif [ -n "$DEMO_PW" ]; then
    info "using DEMO_PASSWORD: $DEMO_PW"
  fi
  if [ -z "$DEMO_PW" ]; then
    DEMO_PW="$(rand 16)"; GENERATED_PW=1
    info "generated a password (shown at the end how to read it)"
  else
    info "using the password you chose"
  fi
fi

# ---------------------------------------------------------------- 3. GitOps operator
say "OpenShift GitOps operator ($GITOPS_CHANNEL)"
oc apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: openshift-gitops-operator
---
apiVersion: operators.coreos.com/v1
kind: OperatorGroup
metadata:
  name: openshift-gitops-operator
  namespace: openshift-gitops-operator
spec: {}
---
apiVersion: operators.coreos.com/v1alpha1
kind: Subscription
metadata:
  name: openshift-gitops-operator
  namespace: openshift-gitops-operator
spec:
  channel: ${GITOPS_CHANNEL}
  name: openshift-gitops-operator
  source: redhat-operators
  sourceNamespace: openshift-marketplace
  installPlanApproval: Automatic
EOF
info "waiting for the operator and the openshift-gitops Argo CD (a few minutes)"
for _ in $(seq 1 90); do
  oc get argocd openshift-gitops -n openshift-gitops >/dev/null 2>&1 \
    && [ "$(oc get deploy openshift-gitops-server -n openshift-gitops -o jsonpath='{.status.readyReplicas}' 2>/dev/null)" = "1" ] && break
  sleep 10
done
[ "$(oc get deploy openshift-gitops-server -n openshift-gitops -o jsonpath='{.status.readyReplicas}' 2>/dev/null)" = "1" ] \
  || die "openshift-gitops Argo CD did not become ready"
info "openshift-gitops is ready"
enable_console_plugin gitops-plugin 120

# ---------------------------------------------------------------- 4. Argo CD configuration
say "Argo CD configuration"
oc apply -f - <<'EOF'
# The platform Argo CD installs operators and CRDs, so its controller needs cluster-admin.
# Apps created by software templates are confined by the 'demo-apps' AppProject instead.
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: openshift-gitops-controller-cluster-admin
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: cluster-admin
subjects:
  - kind: ServiceAccount
    name: openshift-gitops-argocd-application-controller
    namespace: openshift-gitops
EOF
# Health checks: Applications count as healthy only once Synced (so sync waves wait),
# Backstage CRs only once deployed. Plus an API account for the Developer Hub Argo CD
# plugin, limited to the demo projects (demo-apps, team-*), and read-only access to all
# demo projects for the platform team (OpenShift group rhdh-demo-platform-admins). Other
# demo users see only their team's project: the demo layer's team-access hook makes the
# projects team-<team> with a read-only role for the team's OpenShift group.
# (patch on stdin, not via "$(cat <<EOF)": bash 3.2 mis-parses heredocs with parentheses inside $(…))
oc patch argocd openshift-gitops -n openshift-gitops --type merge --patch-file /dev/stdin >/dev/null <<'EOF'
{
 "spec": {
  "extraConfig": {
   "accounts.rhdh": "apiKey"
  },
  "rbac": {
   "policy": "g, system:cluster-admins, role:admin\ng, cluster-admins, role:admin\np, rhdh, applications, *, demo-apps/*, allow\np, rhdh, applications, *, team-*/*, allow\np, rhdh, projects, get, demo-apps, allow\np, rhdh, projects, get, team-*, allow\np, rhdh, clusters, get, *, allow\np, role:demo-viewer, applications, get, demo-apps/*, allow\np, role:demo-viewer, applications, get, team-*/*, allow\np, role:demo-viewer, projects, get, demo-apps, allow\np, role:demo-viewer, projects, get, team-*, allow\np, role:demo-viewer, logs, get, demo-apps/*, allow\np, role:demo-viewer, logs, get, team-*/*, allow\ng, rhdh-demo-platform-admins, role:demo-viewer\n",
   "defaultPolicy": "",
   "scopes": "[groups]"
  },
  "resourceHealthChecks": [
   {
    "group": "argoproj.io",
    "kind": "Application",
    "check": "hs = {status = \"Progressing\", message = \"\"}\nif obj.status ~= nil then\n  if obj.status.health ~= nil then\n    hs.status = obj.status.health.status\n    if obj.status.health.message ~= nil then hs.message = obj.status.health.message end\n  end\n  -- an Application whose source can't be read has no resources and would count as\n  -- Healthy; only treat it as done once it is Synced (so sync waves really wait)\n  if obj.status.sync == nil or obj.status.sync.status ~= \"Synced\" then\n    hs.status = \"Progressing\"\n    hs.message = \"waiting for the application to sync\"\n  end\n  if obj.status.operationState ~= nil and obj.status.operationState.phase == \"Running\" then\n    hs.status = \"Progressing\"\n  end\nend\nreturn hs\n"
   },
   {
    "group": "rhdh.redhat.com",
    "kind": "Backstage",
    "check": "hs = {status = \"Progressing\", message = \"waiting for Developer Hub\"}\nif obj.status ~= nil and obj.status.conditions ~= nil then\n  for _, c in ipairs(obj.status.conditions) do\n    if c.type == \"Config\" and c.status == \"False\" then\n      hs.status = \"Degraded\"\n      hs.message = c.message\n      return hs\n    end\n  end\n  for _, c in ipairs(obj.status.conditions) do\n    if c.type == \"Deployed\" then\n      if c.status == \"True\" then hs.status = \"Healthy\" end\n      if c.message ~= nil then hs.message = c.message end\n    end\n  end\nend\nreturn hs\n"
   }
  ]
 }
}
EOF
info "controller has cluster-admin; health checks (Application, Backstage) and 'rhdh' account configured"
# Argo CD (OpenShift login) maps the OpenShift group cluster-admins to role:admin. Being
# cluster-admin through a ClusterRoleBinding to the user isn't a group, so add the admin.
oc get group cluster-admins >/dev/null 2>&1 || oc adm groups new cluster-admins >/dev/null
oc adm groups add-users cluster-admins "$ADMIN_USER" >/dev/null
info "Argo CD admin: $ADMIN_USER (OpenShift group cluster-admins)"

# OpenShift console logout: the console only ends its own session; the Keycloak session
# stays, so the console signs the user straight back in. Send the browser to Keycloak's
# logout afterwards (then back to the console's login). Left alone if already set.
SSO_ISSUER="https://sso.${APPS_DOMAIN}/realms/sso"
OCP_CLIENT="$(oc get oauth cluster -o jsonpath="{.spec.identityProviders[?(@.openID.issuer==\"${SSO_ISSUER}\")].openID.clientID}")"
CONSOLE_URL="$(oc get console.config.openshift.io cluster -o jsonpath='{.status.consoleURL}')"
if [ -n "$(oc get console.config.openshift.io cluster -o jsonpath='{.spec.authentication.logoutRedirect}')" ]; then
  info "console logout redirect already set"
elif [ -n "$OCP_CLIENT" ] && [ -n "$CONSOLE_URL" ]; then
  back="$(printf '%s' "${CONSOLE_URL%/}/" | sed 's|:|%3A|g; s|/|%2F|g')"
  oc patch console.config.openshift.io cluster --type merge \
    -p '{"spec":{"authentication":{"logoutRedirect":"'"${SSO_ISSUER}/protocol/openid-connect/logout?client_id=${OCP_CLIENT}&post_logout_redirect_uri=${back}"'"}}}' >/dev/null
  info "console logout also signs out of Keycloak"
else
  info "no OpenShift identity provider for ${SSO_ISSUER}; console logout redirect not set"
fi

# ---------------------------------------------------------------- 5. namespaces and secrets
say "Namespaces and secrets"
for ns in gitlab rhdh; do
  oc get namespace "$ns" >/dev/null 2>&1 || oc create namespace "$ns" >/dev/null
done
# create a Secret only if it doesn't exist yet, so re-runs never rotate credentials
ensure_secret() { # ns name key=value...
  local ns="$1" name="$2"; shift 2
  if oc get secret "$name" -n "$ns" >/dev/null 2>&1; then info "secret $ns/$name exists"; return; fi
  local args=(); for kv in "$@"; do args+=("--from-literal=$kv"); done
  oc create secret generic "$name" -n "$ns" "${args[@]}" >/dev/null
  info "secret $ns/$name created"
}
RHDH_CLIENT_SECRET="$(oc get secret demo-credentials -n keycloak -o jsonpath='{.data.RHDH_CLIENT_SECRET}' 2>/dev/null | base64 -d || true)"
GITLAB_CLIENT_SECRET="$(oc get secret demo-credentials -n keycloak -o jsonpath='{.data.GITLAB_CLIENT_SECRET}' 2>/dev/null | base64 -d || true)"
RHDH_CLIENT_SECRET="${RHDH_CLIENT_SECRET:-$(rand 40)}"
GITLAB_CLIENT_SECRET="${GITLAB_CLIENT_SECRET:-$(rand 40)}"

ensure_secret keycloak demo-credentials \
  "DEMO_PASSWORD=$DEMO_PW" "RHDH_CLIENT_SECRET=$RHDH_CLIENT_SECRET" "GITLAB_CLIENT_SECRET=$GITLAB_CLIENT_SECRET"
ensure_secret gitlab gitlab-secrets \
  "GITLAB_ROOT_PASSWORD=$(rand 24)" "GITLAB_OIDC_CLIENT_SECRET=$GITLAB_CLIENT_SECRET"
ensure_secret rhdh rhdh-secrets \
  "SESSION_SECRET=$(rand 48)" "BACKEND_SECRET=$(rand 48)" \
  "KEYCLOAK_BASE_URL=https://sso.${APPS_DOMAIN}" "KEYCLOAK_REALM=sso" "KEYCLOAK_LOGIN_REALM=sso" \
  "KEYCLOAK_CLIENT_ID=rhdh" "KEYCLOAK_CLIENT_SECRET=$RHDH_CLIENT_SECRET"
# filled in by the seed Jobs (GitLab token, Argo CD token); placeholders until then
ensure_secret rhdh rhdh-integrations "GITLAB_TOKEN=pending" "ARGOCD_TOKEN=pending"
# Registry login for the dynamic-plugin installer (Red Hat plug-ins on registry.redhat.io,
# e.g. the Ansible plug-ins): the registry.redhat.io entry of the cluster pull secret, nothing
# else. The Operator mounts this Secret name into the installer only (~/.config/containers).
# Refreshed on every run, so a renewed pull secret reaches it.
registry_auth() {
  oc get secret pull-secret -n openshift-config -o jsonpath='{.data.\.dockerconfigjson}' | base64 -d \
    | python3 -c 'import json,sys; a=json.load(sys.stdin)["auths"]; print(json.dumps({"auths": {"registry.redhat.io": a["registry.redhat.io"]}}))'
}
if ! command -v python3 >/dev/null; then
  info "python3 not found; secret rhdh/dynamic-plugins-registry-auth not created (only needed for components.ansible)"
elif REG_AUTH="$(registry_auth 2>/dev/null)"; then
  printf '%s' "$REG_AUTH" | oc create secret generic dynamic-plugins-registry-auth -n rhdh \
    --from-file=auth.json=/dev/stdin --dry-run=client -o yaml | oc apply -f - >/dev/null
  info "secret rhdh/dynamic-plugins-registry-auth: registry.redhat.io login from the cluster pull secret"
else
  info "cluster pull secret has no registry.redhat.io login; plug-ins from there (Ansible) won't install"
fi
unset REG_AUTH
unset DEMO_PW RHDH_CLIENT_SECRET GITLAB_CLIENT_SECRET

# ---------------------------------------------------------------- 6. root Application
say "Root Application"
# On a re-run the components are already Healthy at the old revision; remember it so the
# wait below starts only after Argo CD has picked up the new one.
old_rev="$(oc get applications.argoproj.io rhdh-demo -n openshift-gitops -o jsonpath='{.status.sync.revision}' 2>/dev/null || true)"
oc apply -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: rhdh-demo
  namespace: openshift-gitops
  finalizers: [resources-finalizer.argocd.argoproj.io]
spec:
  project: default
  destination: {server: https://kubernetes.default.svc, namespace: openshift-gitops}
  source:
    repoURL: ${REPO_URL}
    targetRevision: ${REVISION}
    path: charts/root
    helm:
      valuesObject:
        appsDomain: ${APPS_DOMAIN}
        repoURL: ${REPO_URL}
        targetRevision: ${REVISION}
        adminUser: ${ADMIN_USER}
  syncPolicy:
    automated: {prune: true, selfHeal: true}
    retry: {limit: 10, backoff: {duration: 30s, factor: 2, maxDuration: 5m}}
EOF

say "Waiting for the components (up to ${WAIT_MINUTES} min; GitLab's first start takes ~10 min)"
end=$(( $(date +%s) + WAIT_MINUTES * 60 ))
if [ -n "$old_rev" ]; then
  oc annotate applications.argoproj.io rhdh-demo -n openshift-gitops argocd.argoproj.io/refresh=hard --overwrite >/dev/null
  for _ in $(seq 1 18); do
    rev="$(oc get applications.argoproj.io rhdh-demo -n openshift-gitops -o jsonpath='{.status.sync.revision}' 2>/dev/null || true)"
    [ "$rev" != "$old_rev" ] && { info "re-run: new revision ${rev:0:7}, waiting for the components to roll it out"; sleep 60; break; }
    sleep 10
  done
fi
while :; do
  rows="$(oc get applications.argoproj.io -n openshift-gitops -o jsonpath='{range .items[*]}{.metadata.name}={.status.sync.status}/{.status.health.status} {end}' 2>/dev/null || true)"
  printf '   %s %s\n' "$(date +%H:%M:%S)" "$rows"
  if [ -n "$rows" ] && ! echo "$rows" | tr ' ' '\n' | grep -v '^$' | grep -qv '=Synced/Healthy'; then
    echo "$rows" | grep -q 'developer-hub=' && break
  fi
  [ "$(date +%s)" -lt "$end" ] || { info "not all components are Synced/Healthy yet; check them in Argo CD"; break; }
  sleep 30
done
# OpenShift Pipelines is installed by Argo CD (component operators); its plugin exists by now
enable_console_plugin pipelines-console-plugin 300

# ---------------------------------------------------------------- 7. users and roles
say "Done"
info "Developer Hub: https://developer-hub.${APPS_DOMAIN}"
info "GitLab:        https://gitlab.${APPS_DOMAIN}   (sign in with Keycloak)"
info "Argo CD:       https://openshift-gitops-server-openshift-gitops.${APPS_DOMAIN}"

say "Users"
# From the cluster: the team groups the demo layer's team-access hook made, and the
# Developer Hub roles it bound (ConfigMap rhdh/rbac-policies).
teams="$(oc get groups -l rhdh-demo/team-access=true -o go-template='{{range .items}}{{.metadata.name}}{{range .users}} {{.}}{{end}}{{"\n"}}{{end}}' 2>/dev/null || true)"
policy="$(oc get configmap rbac-policies -n rhdh -o jsonpath='{.data.rbac-policy\.csv}' 2>/dev/null || true)"
if [ -z "$teams" ] || [ -z "$policy" ]; then
  info "the demo organisation isn't applied yet; check again later with this script or in Developer Hub"
else
  printf '   %-20s %-24s %-24s %s\n' "User" "Team" "Developer Hub role" "Argo CD"
  echo "$teams" | while read -r team users; do
    [ -n "$team" ] && [ "$team" != rhdh-demo-platform-admins ] || continue
    role="$(echo "$policy" | sed -n "s|^g, group:default/${team}, role:default/||p" | head -1)"
    case "$role" in
      platform-admin) argo="all demo apps" ;;
      *) argo="its team's apps (project team-${team})" ;;
    esac
    for u in $users; do printf '   %-20s %-24s %-24s %s\n' "$u" "$team" "${role:-none}" "$argo"; done
  done
fi
printf '   %-20s %-24s %-24s %s\n' "$ADMIN_USER" "(cluster admin)" "super user (all)" "admin (all apps)"
echo
case "$GENERATED_PW" in
  0) info "The demo users share the password you chose (also in Secret keycloak/demo-credentials)." ;;
  *) info "The demo users share one password; read it with:"
     info "  oc get secret demo-credentials -n keycloak -o jsonpath='{.data.DEMO_PASSWORD}' | base64 -d" ;;
esac
info "$ADMIN_USER signs in with the cluster admin's own password."
