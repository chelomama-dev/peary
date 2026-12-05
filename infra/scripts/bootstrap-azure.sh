#!/usr/bin/env bash
#
# Prepares the owner's Azure subscription and the GitHub environment "production" for .github/workflows/deploy.yml
# (ADR 0008). Run it once by hand, the day Peary goes to Azure: until then nothing in Azure exists and nothing costs.
#
#   az login                               # the subscription's own tenant, not the External ID one
#   gh auth login                          # to write the environment's variables
#   infra/scripts/bootstrap-azure.sh --subscription <id> --entra-tenant-id <External ID tenant id> \
#     --entra-api-client-id <peary-api client id> --alert-email <you@...>
#
# What it does, idempotently:
#   1. Registers the resource providers main.bicep uses and creates the resource group peary-prod-rg (spaincentral).
#   2. Creates the app registration peary-github-deploy with a federated credential for this repo's environment
#      "production": GitHub signs in with OIDC, so no Azure secret is ever stored.
#   3. Gives it, on the resource group only, Contributor and Role Based Access Control Administrator limited by a
#      condition to the six data roles main.bicep assigns.
#   4. Creates the GitHub environment "production" (main only) with the variables deploy.yml reads, and the
#      secret ALERT_EMAIL. You are the SQL and Key Vault admin (the signed-in user).
#
# Checked against Microsoft Learn on 2026-12-05: federated credentials for GitHub Actions use the issuer
# https://token.actions.githubusercontent.com, the audience api://AzureADTokenExchange and the subject
# repo:<owner>/<repo>:environment:<name>; role assignment conditions use version 2.0.

set -euo pipefail

readonly REPO="chelomama-dev/peary"
readonly ENVIRONMENT="production"
readonly RESOURCE_GROUP="peary-prod-rg"
readonly LOCATION="spaincentral"
readonly DEPLOY_APP_NAME="peary-github-deploy"

readonly CONTRIBUTOR="b24988ac-6180-42a0-ab88-20f7382dd24c"
readonly RBAC_ADMIN="f58310d9-a9f6-439a-9e8d-f62e7b41a168"
# The only roles the deploy identity may assign or remove (main.bicep)
readonly ASSIGNABLE_ROLES=(
  "4633458b-17de-408a-b874-0445c86b69e6" # Key Vault Secrets User
  "b86a8fe4-44ce-4948-aee5-eccb2c155cd7" # Key Vault Secrets Officer
  "ba92f5b4-2d11-453d-a403-e96b0029c9fe" # Storage Blob Data Contributor
  "69a216fc-b8fb-44d8-bc22-1f3c2cd27a39" # Azure Service Bus Data Sender
  "4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0" # Azure Service Bus Data Receiver
  "3913510d-42f4-4e42-8a64-420c390055eb" # Monitoring Metrics Publisher
)
readonly PROVIDERS=(
  Microsoft.App Microsoft.OperationalInsights Microsoft.Insights Microsoft.ManagedIdentity Microsoft.KeyVault
  Microsoft.Sql Microsoft.Storage Microsoft.ServiceBus Microsoft.Consumption Microsoft.Portal
)

SUBSCRIPTION_ID=""
ENTRA_TENANT_ID=""
ENTRA_API_CLIENT_ID=""
ALERT_EMAIL=""

usage() {
  cat <<EOF
Usage: $(basename "$0") --subscription <id> --entra-tenant-id <id> --entra-api-client-id <id> --alert-email <email>

  --subscription <id>          Azure subscription to deploy to.
  --entra-tenant-id <id>       The External ID tenant (getpeary), for the API's token issuer.
  --entra-api-client-id <id>   Client ID of peary-api (bootstrap-entra-apps.sh printed it).
  --alert-email <email>        Where the budget and the alerts write (GitHub secret, not a variable).
  -h, --help                   Show this help.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --subscription) SUBSCRIPTION_ID="$2"; shift 2 ;;
    --entra-tenant-id) ENTRA_TENANT_ID="$2"; shift 2 ;;
    --entra-api-client-id) ENTRA_API_CLIENT_ID="$2"; shift 2 ;;
    --alert-email) ALERT_EMAIL="$2"; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$SUBSCRIPTION_ID" || -z "$ENTRA_TENANT_ID" || -z "$ENTRA_API_CLIENT_ID" || -z "$ALERT_EMAIL" ]]; then
  usage >&2
  exit 2
fi

az account set --subscription "$SUBSCRIPTION_ID"
TENANT_ID=$(az account show --query tenantId --output tsv)

echo "==> Resource providers"
for provider in "${PROVIDERS[@]}"; do
  az provider register --namespace "$provider" --output none
done

echo "==> Resource group $RESOURCE_GROUP ($LOCATION)"
az group create --name "$RESOURCE_GROUP" --location "$LOCATION" --tags app=peary env=prod --output none
RG_ID=$(az group show --name "$RESOURCE_GROUP" --query id --output tsv)

echo "==> App registration $DEPLOY_APP_NAME"
APP_ID=$(az ad app list --display-name "$DEPLOY_APP_NAME" --query '[0].appId' --output tsv)
if [[ -z "$APP_ID" ]]; then
  APP_ID=$(az ad app create --display-name "$DEPLOY_APP_NAME" --sign-in-audience AzureADMyOrg --query appId --output tsv)
fi
SP_ID=$(az ad sp list --filter "appId eq '$APP_ID'" --query '[0].id' --output tsv)
if [[ -z "$SP_ID" ]]; then
  SP_ID=$(az ad sp create --id "$APP_ID" --query id --output tsv)
fi

CREDENTIAL_NAME="github-$ENVIRONMENT"
if [[ -z "$(az ad app federated-credential list --id "$APP_ID" --query "[?name=='$CREDENTIAL_NAME'].name" --output tsv)" ]]; then
  az ad app federated-credential create --id "$APP_ID" --parameters "$(jq -n \
    --arg name "$CREDENTIAL_NAME" --arg subject "repo:$REPO:environment:$ENVIRONMENT" \
    '{name: $name, issuer: "https://token.actions.githubusercontent.com", subject: $subject,
      audiences: ["api://AzureADTokenExchange"], description: "GitHub Actions deploy.yml"}')" --output none
fi

echo "==> Roles on $RESOURCE_GROUP"
az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
  --role "$CONTRIBUTOR" --scope "$RG_ID" --output none

roles=$(IFS=,; echo "${ASSIGNABLE_ROLES[*]}")
condition="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$roles})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$roles}))"
az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
  --role "$RBAC_ADMIN" --scope "$RG_ID" --condition "$condition" --condition-version "2.0" --output none

echo "==> GitHub environment $ENVIRONMENT (main only)"
# Created only once: a PUT would also reset reviewers or wait timers added later in GitHub
if ! gh api "repos/$REPO/environments/$ENVIRONMENT" > /dev/null 2>&1; then
  gh api --method PUT "repos/$REPO/environments/$ENVIRONMENT" \
    --input <(echo '{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}') > /dev/null
fi
if [[ -z "$(gh api "repos/$REPO/environments/$ENVIRONMENT/deployment-branch-policies" --jq '.branch_policies[] | select(.name=="main") | .name')" ]]; then
  gh api --method POST "repos/$REPO/environments/$ENVIRONMENT/deployment-branch-policies" -f name=main -f type=branch > /dev/null
fi

ME_UPN=$(az ad signed-in-user show --query userPrincipalName --output tsv)
ME_ID=$(az ad signed-in-user show --query id --output tsv)

set_var() { gh variable set "$1" --env "$ENVIRONMENT" --repo "$REPO" --body "$2"; }
set_var AZURE_CLIENT_ID "$APP_ID"
set_var AZURE_TENANT_ID "$TENANT_ID"
set_var AZURE_SUBSCRIPTION_ID "$SUBSCRIPTION_ID"
set_var AZURE_RESOURCE_GROUP "$RESOURCE_GROUP"
set_var ENTRA_AUTHORITY "https://$ENTRA_TENANT_ID.ciamlogin.com/$ENTRA_TENANT_ID/v2.0"
set_var ENTRA_AUDIENCE "$ENTRA_API_CLIENT_ID"
set_var SQL_ADMIN_LOGIN "$ME_UPN"
set_var SQL_ADMIN_OBJECT_ID "$ME_ID"
set_var KEY_VAULT_OWNER_OBJECT_ID "$ME_ID"
set_var FIREBASE_SECRET_ENABLED false
set_var GRAPH_SECRET_ENABLED false
# The budget's start date never moves once set
if [[ -z "$(gh variable get BUDGET_START_DATE --env "$ENVIRONMENT" --repo "$REPO" 2>/dev/null || true)" ]]; then
  set_var BUDGET_START_DATE "$(date -u +%Y-%m-01)"
fi
gh secret set ALERT_EMAIL --env "$ENVIRONMENT" --repo "$REPO" --body "$ALERT_EMAIL"

cat <<EOF

Done. Next (infra/README.md, "Go live"):
  1. Actions > Deploy > Run workflow with "infra_only" ticked.
  2. Make the GHCR package peary-api public.
  3. infra/scripts/grant-sql.sh
  4. Actions > Deploy > Run workflow.
EOF
