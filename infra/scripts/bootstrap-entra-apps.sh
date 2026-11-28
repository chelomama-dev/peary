#!/usr/bin/env bash
#
# Creates or updates Peary's two app registrations in its Entra External ID tenant (ADR 0001):
#
#   peary-api      exposes the delegated scope access_as_user, issues v2 access tokens with the email claim
#   peary-android  public client (no secret) with msauth:// redirect URIs, consented to call peary-api
#
# Idempotent: apps are found by display name and updated in place, never duplicated. Run it once by hand after
# creating the external tenant and signing in to it:
#
#   az login --tenant <tenant id> --allow-no-subscriptions
#   infra/scripts/bootstrap-entra-apps.sh --tenant-id <tenant id> \
#       --android-signature-hash <debug hash> [--android-signature-hash <release hash>]
#
# It writes nothing to disk and creates no secrets: it prints the (non-secret) IDs the API and the app need.
#
# Microsoft Graph v1.0 behaviour relied on, checked against Microsoft Learn on 2026-11-28:
#   - application.api.requestedAccessTokenVersion = 2 and identifier URI api://<appId>
#   - Android redirect URIs live in application.publicClient.redirectUris
#   - POST /oauth2PermissionGrants with consentType AllPrincipals grants tenant-wide (admin) consent
#   - GET /identity/authenticationEventsFlows lists user flows (externalUsersSelfServiceSignUpEventsFlow); apps are
#     linked with POST .../conditions/applications/includeApplications {appId}. An app can be in one flow only,
#     and the call needs EventListener.ReadWrite.All (role: External ID User Flow Administrator or higher).
#   - `az rest` gets a Graph token for the signed-in account when the URL is graph.microsoft.com.

set -euo pipefail

readonly GRAPH="https://graph.microsoft.com/v1.0"
readonly GRAPH_APP_ID="00000003-0000-0000-c000-000000000000"
# Well-known delegated permission IDs of Microsoft Graph (the same in every tenant)
readonly GRAPH_OPENID="37f7f235-527c-4136-accd-4a02d197296e"
readonly GRAPH_OFFLINE_ACCESS="7427e0e9-2fba-42fe-b0c0-848c9e6a8182"
readonly GRAPH_PROFILE="14dad69e-099b-42c9-810b-d002981feec1"
readonly GRAPH_EMAIL="64a6cdd6-aab1-4aaf-94b8-3cc8405e90d0"

readonly API_NAME="peary-api"
readonly ANDROID_NAME="peary-android"
readonly SCOPE_VALUE="access_as_user"
readonly ANDROID_PACKAGE="dev.chelomama.peary"

TENANT_ID=""
USER_FLOW="signup-signin"
DRY_RUN=false
SIGNATURE_HASHES=()

usage() {
  cat <<EOF
Usage: $(basename "$0") --tenant-id <id> [--android-signature-hash <hash>]... [--user-flow <name>] [--dry-run]

Creates or updates the peary-api and peary-android app registrations in the Entra External ID tenant you are
signed in to with 'az login --tenant <id> --allow-no-subscriptions', and prints the values to configure.

Options:
  --tenant-id <id>                 External tenant ID (GUID). Must match the signed-in tenant.
  --android-signature-hash <hash>  Base64 SHA-1 of an Android signing certificate. Repeat it for the debug and
                                   release keys. The redirect URIs are set to exactly these; without any, the
                                   existing ones are kept.
  --user-flow <name>               User flow to link both apps to, if it exists (default: signup-signin).
  --dry-run                        Print the Graph calls instead of making them (no sign-in needed).
  -h, --help                       Show this help.

Android debug signature hash:
  keytool -exportcert -alias androiddebugkey -keystore ~/.android/debug.keystore -storepass android \\
    | openssl sha1 -binary | openssl base64
EOF
}

log() { printf '==> %s\n' "$*" >&2; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# graph METHOD PATH [BODY]: calls Microsoft Graph and prints the JSON response (empty for 204).
# With --dry-run it prints the call to stderr and answers with a placeholder: an empty list for a GET and an
# object with placeholder IDs for a POST, so the rest of the script can run end to end.
graph() {
  local method=$1 path=$2 body=${3:-}
  if [[ $DRY_RUN == true ]]; then
    printf '[dry-run] %s %s%s\n' "$method" "$GRAPH" "$path" >&2
    [[ -n $body ]] && jq . <<<"$body" | sed 's/^/[dry-run]   /' >&2
    case $method in
      GET) echo '{"value":[]}' ;;
      POST) jq -c '(.displayName // ((.appId // "object") | sub("^<app id of (?<n>.*)>$"; "\(.n)") + " service principal")) as $n
                   | {id: "<object id of \($n)>", appId: "<app id of \($n)>"}' <<<"${body:-{\}}" ;;
      *) echo '' ;;
    esac
    return 0
  fi
  local args=(rest --method "$method" --url "$GRAPH$path" --only-show-errors)
  [[ -n $body ]] && args+=(--headers "Content-Type=application/json" --body "$body")
  az "${args[@]}"
}

# filter_eq FIELD VALUE: a URL-encoded $filter=FIELD eq 'VALUE' query string
filter_eq() {
  local expr
  expr=$(jq -rn --arg f "$1" --arg v "${2//\'/\'\'}" '"\($f) eq '"'"'\($v)'"'"'" | @uri')
  printf '%s' "\$filter=$expr"
}

new_guid() {
  if command -v uuidgen >/dev/null; then uuidgen | tr '[:upper:]' '[:lower:]'
  else cat /proc/sys/kernel/random/uuid; fi
}

# find_or_create_app NAME: prints the application object (JSON) with that display name, creating it if missing
find_or_create_app() {
  local name=$1 found count
  found=$(graph GET "/applications?$(filter_eq displayName "$name")")
  count=$(jq '.value | length' <<<"$found")
  if ((count > 1)); then
    die "There are $count app registrations named '$name'. Delete the extra ones and run the script again."
  elif ((count == 1)); then
    log "Found $name"
    jq '.value[0]' <<<"$found"
  else
    log "Creating $name"
    graph POST /applications "$(jq -n --arg n "$name" '{displayName: $n, signInAudience: "AzureADMyOrg"}')"
  fi
}

# ensure_service_principal APP_ID: prints the object id of the app's service principal, creating it if missing
ensure_service_principal() {
  local app_id=$1 found
  found=$(graph GET "/servicePrincipals?$(filter_eq appId "$app_id")")
  if (($(jq '.value | length' <<<"$found") > 0)); then
    jq -r '.value[0].id' <<<"$found"
  else
    log "Creating the service principal of $app_id"
    graph POST /servicePrincipals "$(jq -n --arg a "$app_id" '{appId: $a}')" | jq -r '.id'
  fi
}

# grant_admin_consent CLIENT_SP_ID RESOURCE_SP_ID SCOPES: tenant-wide delegated consent, created or updated
grant_admin_consent() {
  local client=$1 resource=$2 scopes=$3 grants grant_id
  grants=$(graph GET "/oauth2PermissionGrants?$(filter_eq clientId "$client")")
  grant_id=$(jq -r --arg r "$resource" \
    'first(.value[] | select(.resourceId == $r and .consentType == "AllPrincipals") | .id) // empty' <<<"$grants")
  if [[ -n $grant_id ]]; then
    graph PATCH "/oauth2PermissionGrants/$grant_id" "$(jq -n --arg s "$scopes" '{scope: $s}')" >/dev/null
  else
    graph POST /oauth2PermissionGrants "$(jq -n --arg c "$client" --arg r "$resource" --arg s "$scopes" \
      '{clientId: $c, consentType: "AllPrincipals", resourceId: $r, scope: $s}')" >/dev/null
  fi
}

# link_to_user_flow FLOW_ID APP_ID NAME: best effort, warns instead of failing
link_to_user_flow() {
  local flow_id=$1 app_id=$2 name=$3 linked
  linked=$(graph GET "/identity/authenticationEventsFlows/$flow_id/conditions/applications/includeApplications")
  if jq -e --arg a "$app_id" 'any(.value[]; .appId == $a)' <<<"$linked" >/dev/null; then
    log "$name is already linked to the user flow"
  elif graph POST "/identity/authenticationEventsFlows/$flow_id/conditions/applications/includeApplications" \
      "$(jq -n --arg a "$app_id" '{"@odata.type": "#microsoft.graph.authenticationConditionApplication", appId: $a}')" \
      >/dev/null; then
    log "Linked $name to the user flow"
  else
    warn "Could not link $name to the user flow (it may already be in another flow). Link it in the portal."
    return 1
  fi
}

# --- Arguments ---------------------------------------------------------------------------------------------------

while (($# > 0)); do
  case $1 in
    --tenant-id) TENANT_ID=${2:-}; shift 2 ;;
    --android-signature-hash) SIGNATURE_HASHES+=("${2:-}"); shift 2 ;;
    --user-flow) USER_FLOW=${2:-}; shift 2 ;;
    --dry-run) DRY_RUN=true; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "Unknown option: $1" ;;
  esac
done

guid_re='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
[[ $TENANT_ID =~ $guid_re ]] || { usage >&2; die "--tenant-id must be the tenant ID (a GUID)."; }
TENANT_ID=$(tr '[:upper:]' '[:lower:]' <<<"$TENANT_ID")
for hash in "${SIGNATURE_HASHES[@]}"; do
  # Base64 of a 20-byte SHA-1 is always 28 characters ending in '='
  [[ $hash =~ ^[A-Za-z0-9+/]{27}=$ ]] ||
    die "'$hash' doesn't look like a base64 SHA-1 signature hash (28 characters ending in '=')."
done

# --- Prerequisites -----------------------------------------------------------------------------------------------

command -v jq >/dev/null || die "jq is required (https://jqlang.org)."
if [[ $DRY_RUN == true ]]; then
  log "Dry run: no Graph calls are made, IDs below are placeholders"
else
  command -v az >/dev/null || die "The Azure CLI (az) is required."
  signed_in=$(az account show --query tenantId -o tsv 2>/dev/null) ||
    die "Not signed in. Run: az login --tenant $TENANT_ID --allow-no-subscriptions"
  [[ ${signed_in,,} == "$TENANT_ID" ]] ||
    die "Signed in to tenant $signed_in, not $TENANT_ID. Run: az login --tenant $TENANT_ID --allow-no-subscriptions"
  log "Signed in to tenant $TENANT_ID"
fi

# --- peary-api ---------------------------------------------------------------------------------------------------

api=$(find_or_create_app "$API_NAME")
api_object_id=$(jq -r '.id' <<<"$api")
api_app_id=$(jq -r '.appId' <<<"$api")

# Keep the scope's id across runs: Graph refuses to change or drop an enabled scope's id
scope_id=$(jq -r --arg v "$SCOPE_VALUE" \
  'first(.api.oauth2PermissionScopes[]? | select(.value == $v) | .id) // empty' <<<"$api")
[[ -n $scope_id ]] || scope_id=$(new_guid)

log "Configuring $API_NAME: identifier URI, scope $SCOPE_VALUE, v2 tokens, email claim"
api_patch=$(jq -n --argjson current "$api" --arg appId "$api_app_id" --arg id "$scope_id" --arg v "$SCOPE_VALUE" '
  {
    identifierUris: ["api://\($appId)"],
    api: {
      requestedAccessTokenVersion: 2,
      # Other scopes, if someone added any, are kept as they are
      oauth2PermissionScopes: ([$current.api.oauth2PermissionScopes[]? | select(.value != $v)] + [{
        id: $id,
        value: $v,
        type: "User",
        isEnabled: true,
        adminConsentDisplayName: "Access Peary",
        adminConsentDescription: "Lets the app call the Peary API as the signed-in user.",
        userConsentDisplayName: "Access Peary",
        userConsentDescription: "Lets the app use Peary on your behalf."
      }])
    },
    optionalClaims: {
      accessToken: [{name: "email", essential: false}],
      idToken: ($current.optionalClaims.idToken // []),
      saml2Token: ($current.optionalClaims.saml2Token // [])
    }
  }')
graph PATCH "/applications/$api_object_id" "$api_patch" >/dev/null
api_sp_id=$(ensure_service_principal "$api_app_id")

# --- peary-android -----------------------------------------------------------------------------------------------

android=$(find_or_create_app "$ANDROID_NAME")
android_object_id=$(jq -r '.id' <<<"$android")
android_app_id=$(jq -r '.appId' <<<"$android")

if ((${#SIGNATURE_HASHES[@]} > 0)); then
  redirect_uris=$(for hash in "${SIGNATURE_HASHES[@]}"; do
    jq -n --arg p "$ANDROID_PACKAGE" --arg h "$hash" '"msauth://\($p)/\($h | @uri)"'
  done | jq -s 'unique')
else
  warn "No --android-signature-hash given: keeping the redirect URIs $ANDROID_NAME already has."
  redirect_uris=$(jq '.publicClient.redirectUris // []' <<<"$android")
fi

log "Configuring $ANDROID_NAME: public client, redirect URIs, permissions on $API_NAME and Graph"
android_patch=$(jq -n --argjson uris "$redirect_uris" --arg api "$api_app_id" --arg scope "$scope_id" \
  --arg graph "$GRAPH_APP_ID" --arg openid "$GRAPH_OPENID" --arg offline "$GRAPH_OFFLINE_ACCESS" \
  --arg profile "$GRAPH_PROFILE" --arg email "$GRAPH_EMAIL" '
  {
    isFallbackPublicClient: true,
    publicClient: {redirectUris: $uris},
    requiredResourceAccess: [
      {resourceAppId: $api, resourceAccess: [{id: $scope, type: "Scope"}]},
      {resourceAppId: $graph, resourceAccess: [$openid, $offline, $profile, $email | {id: ., type: "Scope"}]}
    ]
  }')
graph PATCH "/applications/$android_object_id" "$android_patch" >/dev/null
android_sp_id=$(ensure_service_principal "$android_app_id")

log "Granting admin consent to $ANDROID_NAME"
grant_admin_consent "$android_sp_id" "$api_sp_id" "$SCOPE_VALUE"
graph_sp_id=$(ensure_service_principal "$GRAPH_APP_ID")
grant_admin_consent "$android_sp_id" "$graph_sp_id" "openid offline_access profile email"

# --- User flow (best effort) -------------------------------------------------------------------------------------

manual_flow_step=""
flows=$(graph GET /identity/authenticationEventsFlows) || flows='{"value":[]}'
flow_id=$(jq -r --arg n "$USER_FLOW" 'first(.value[] | select(.displayName == $n) | .id) // empty' <<<"$flows")
if [[ -z $flow_id ]]; then
  warn "User flow '$USER_FLOW' not found."
  manual_flow_step="Create the '$USER_FLOW' user flow and add $API_NAME and $ANDROID_NAME to it (Entra admin center > External Identities > User flows > $USER_FLOW > Applications)."
else
  linked_all=true
  link_to_user_flow "$flow_id" "$api_app_id" "$API_NAME" || linked_all=false
  link_to_user_flow "$flow_id" "$android_app_id" "$ANDROID_NAME" || linked_all=false
  [[ $linked_all == true ]] ||
    manual_flow_step="Add $API_NAME and $ANDROID_NAME to the '$USER_FLOW' user flow in the Entra admin center (User flows > $USER_FLOW > Applications)."
fi

# --- Output ------------------------------------------------------------------------------------------------------

authority="https://$TENANT_ID.ciamlogin.com/$TENANT_ID/v2.0"
api_scope="api://$api_app_id/$SCOPE_VALUE"

cat <<EOF

Done. Nothing was written to disk; none of these values is a secret, but keep them out of the repo.

API (src/Peary.Api), in user secrets for local runs:
  Entra:Authority = $authority
  Entra:Audience  = $api_app_id

  dotnet user-secrets init --project src/Peary.Api   # once, if the project has no UserSecretsId yet
  dotnet user-secrets set "Entra:Authority" "$authority" --project src/Peary.Api
  dotnet user-secrets set "Entra:Audience" "$api_app_id" --project src/Peary.Api

App: save this as mobile/config/azure.json (git-ignored) and run with --dart-define-from-file=config/azure.json
EOF
jq -n --arg tenant "$TENANT_ID" --arg client "$android_app_id" --arg scope "$api_scope" \
  '{API_BASE_URL: "http://10.0.2.2:5080", ENTRA_TENANT_ID: $tenant, ENTRA_CLIENT_ID: $client, ENTRA_API_SCOPE: $scope}'

if [[ -n $manual_flow_step ]]; then
  printf '\nManual step left:\n  %s\n' "$manual_flow_step"
fi

cat <<'EOF'

Android debug signature hash (for --android-signature-hash), from the debug keystore:
  keytool -exportcert -alias androiddebugkey -keystore ~/.android/debug.keystore -storepass android \
    | openssl sha1 -binary | openssl base64
EOF
