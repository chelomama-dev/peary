#!/usr/bin/env bash
#
# Creates the database users of Peary's Azure SQL database (ADR 0008), once, after the first deploy with
# "infra_only". Run it as yourself: you are the server's Microsoft Entra admin, and only an Entra principal can
# create Entra users.
#
#   az login
#   infra/scripts/grant-sql.sh
#
#   peary-prod-api-id     the API's managed identity: reads and writes data
#   peary-github-deploy   the deploy workflow: also changes the schema (EF Core migrations)
#
# Needs go-sqlcmd (https://learn.microsoft.com/sql/tools/sqlcmd/go-sqlcmd-utility). It opens the server's firewall
# to your IP while it runs and closes it again, whatever happens. Idempotent.
#
# Checked against Microsoft Learn on 2026-12-05: CREATE USER ... FROM EXTERNAL PROVIDER, run by a Microsoft Entra
# user, looks the principal up by display name with that user's own permissions (no Directory Readers role needed
# for the server).

set -euo pipefail

readonly RESOURCE_GROUP="peary-prod-rg"
readonly DATABASE="pearydb"
readonly API_IDENTITY="peary-prod-api-id"
readonly DEPLOY_APP_NAME="peary-github-deploy"

command -v sqlcmd > /dev/null || { echo "sqlcmd (go-sqlcmd) is not installed." >&2; exit 1; }

SERVER=$(az sql server list --resource-group "$RESOURCE_GROUP" --query '[0].name' --output tsv)
FQDN=$(az sql server show --resource-group "$RESOURCE_GROUP" --name "$SERVER" --query fullyQualifiedDomainName --output tsv)
API_OBJECT_ID=$(az identity show --resource-group "$RESOURCE_GROUP" --name "$API_IDENTITY" --query principalId --output tsv)
DEPLOY_APP_ID=$(az ad app list --display-name "$DEPLOY_APP_NAME" --query '[0].appId' --output tsv)
DEPLOY_OBJECT_ID=$(az ad sp list --filter "appId eq '$DEPLOY_APP_ID'" --query '[0].id' --output tsv)

if [[ -z "$SERVER" || -z "$API_OBJECT_ID" || -z "$DEPLOY_OBJECT_ID" ]]; then
  echo "Run bootstrap-azure.sh and the deploy workflow with infra_only first." >&2
  exit 1
fi

RULE="grant-sql-$(date +%s)"
MY_IP=$(curl --silent --fail --max-time 10 https://api.ipify.org)
RULE_CREATED=false
close_firewall() {
  if [[ "$RULE_CREATED" == "true" ]]; then
    az sql server firewall-rule delete --resource-group "$RESOURCE_GROUP" --server "$SERVER" --name "$RULE" --output none
  fi
}
trap close_firewall EXIT
az sql server firewall-rule create --resource-group "$RESOURCE_GROUP" --server "$SERVER" --name "$RULE" \
  --start-ip-address "$MY_IP" --end-ip-address "$MY_IP" --output none
RULE_CREATED=true

user_sql() { # display name, roles...
  local name="$1"
  shift
  echo "IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'$name')"
  echo "  CREATE USER [$name] FROM EXTERNAL PROVIDER;"
  for role in "$@"; do
    echo "ALTER ROLE [$role] ADD MEMBER [$name];"
  done
}

sqlcmd --server "$FQDN" --database-name "$DATABASE" --authentication-method ActiveDirectoryDefault --exit-on-error \
  --query "$(
    user_sql "$API_IDENTITY" db_datareader db_datawriter
    user_sql "$DEPLOY_APP_NAME" db_datareader db_datawriter db_ddladmin
  )"

echo "Database users ready on $SERVER/$DATABASE. Now run the Deploy workflow without infra_only."
