// Peary in Azure (resource group scope), ADR 0008. Nothing here is deployed until the owner runs the deploy workflow.
// Resource API versions checked against Bicep CLI 0.49.2 on 2026-12-05.

targetScope = 'resourceGroup'

@description('Azure region for every resource (ADR 0008: spaincentral, the cheapest SQL Basic in the EU).')
param location string = resourceGroup().location

@description('Short environment name used in resource names.')
@allowed(['prod'])
param environmentName string = 'prod'

@description('Base prefix for resource names (lowercase letters and digits, so Key Vault and Storage names stay <= 24 chars).')
@minLength(3)
@maxLength(9)
param baseName string = 'peary'

@description('Container image of Peary.Api, tagged with the commit SHA by the deploy workflow.')
param apiImage string = 'ghcr.io/chelomama-dev/peary-api:latest'

@description('False on the first deploy only: everything but the app, so the owner can grant the database users before the API starts (infra/README.md).')
param deployApi bool = true

@description('Entra External ID token issuer: https://<tenant id>.ciamlogin.com/<tenant id>/v2.0 (ADR 0001).')
param entraAuthority string

@description('Application (client) ID of the peary-api app registration: the audience of the access tokens.')
param entraAudience string

@description('Display name or UPN of the Microsoft Entra administrator of the SQL server (the owner).')
param sqlAdminLogin string

@description('Object ID of the Microsoft Entra administrator of the SQL server.')
param sqlAdminObjectId string

@description('Object ID of the user who writes the Key Vault secrets by hand (Key Vault Secrets Officer). Empty grants nobody.')
param keyVaultOwnerObjectId string = ''

@description('Azure SQL DTU tier (ADR 0008): Basic is 5 DTU and 2 GB at a fixed price; S0 and S1 are the online scale-up path.')
@allowed(['Basic', 'S0', 'S1'])
param sqlSkuName string = 'Basic'

@description('True once the Key Vault secret "firebase-credentials" holds the Firebase service account JSON. False: no push notifications.')
param firebaseSecretEnabled bool = false

@description('True once the Key Vault secret "graph-client-secret" exists and graphTenantId/graphClientId are set (ADR 0007). False: account deletions stay pending.')
param graphSecretEnabled bool = false

@description('Tenant ID of the Entra External ID tenant, for Microsoft Graph (ADR 0007). Only used with graphSecretEnabled.')
param graphTenantId string = ''

@description('Client ID of the Graph app registration (ADR 0007). Only used with graphSecretEnabled.')
param graphClientId string = ''

@description('Enable Key Vault purge protection (a purge-protected vault cannot be deleted for 90 days).')
param enableKeyVaultPurgeProtection bool = true

@description('Daily ingestion cap in GB for Log Analytics (decimal string). 0.15 GB/day stays inside the 5 GB monthly free allowance.')
param logAnalyticsDailyQuotaGb string = '0.15'

@description('Region of the Azure Maps account (ADR 0012). Maps accounts exist in a few regions only; on 2026-12-11 the EU ones were westeurope and northeurope.')
@allowed(['westeurope', 'northeurope'])
param mapsLocation string = 'westeurope'

@description('Email address for the budget and the operational alerts. Empty skips the action group, budget and alerts.')
param alertEmail string = ''

@description('Monthly budget for this resource group only, in the billing currency (EUR).')
@minValue(1)
param monthlyBudgetAmount int = 20

@description('First day of the month the recurring budget starts (YYYY-MM-01). Set once (BUDGET_START_DATE) and never changed: it must not move on every deploy.')
param budgetStartDate string

var uniqueSuffix = take(uniqueString(resourceGroup().id), 6)
var namePrefix = '${baseName}-${environmentName}'

// Names the API reads (Peary.Infrastructure): database, queue and blob container
var databaseName = 'pearydb'
var remindersQueueName = 'reminders'
var attachmentsContainerName = 'attachments'
var firebaseSecretName = 'firebase-credentials'
var graphSecretName = 'graph-client-secret'
var secretsMountPath = '/mnt/secrets'

// Built-in role definition IDs
var keyVaultSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'
var keyVaultSecretsOfficerRoleId = 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'
var storageBlobDataContributorRoleId = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'
var serviceBusDataSenderRoleId = '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39'
var serviceBusDataReceiverRoleId = '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0'
var monitoringMetricsPublisherRoleId = '3913510d-42f4-4e42-8a64-420c390055eb'
var azureMapsDataReaderRoleId = '423170ca-a8f6-4b0f-8487-9e4eb8f49bfa'

// ---------------------------------------------------------------------------
// Logs: 30 days at most, as the privacy policy says
// ---------------------------------------------------------------------------

resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: '${namePrefix}-logs-${uniqueSuffix}'
  location: location
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
    workspaceCapping: {
      dailyQuotaGb: json(logAnalyticsDailyQuotaGb)
    }
  }
}

resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: '${namePrefix}-appi-${uniqueSuffix}'
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalytics.id
    RetentionInDays: 30
    // Keyless: the API sends telemetry with its managed identity (Peary.ServiceDefaults)
    DisableLocalAuth: true
  }
}

// ---------------------------------------------------------------------------
// The API's identity: no passwords, keys or connection secrets anywhere
// ---------------------------------------------------------------------------

resource apiIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: '${namePrefix}-api-id'
  location: location
}

resource apiMetricsPublisherRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(appInsights.id, apiIdentity.id, monitoringMetricsPublisherRoleId)
  scope: appInsights
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', monitoringMetricsPublisherRoleId)
    principalId: apiIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// ---------------------------------------------------------------------------
// Key Vault: the Firebase service account and the Graph client secret, written by the owner by hand
// ---------------------------------------------------------------------------

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: '${baseName}${environmentName}kv${uniqueSuffix}'
  location: location
  properties: {
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    enablePurgeProtection: enableKeyVaultPurgeProtection ? true : null
    publicNetworkAccess: 'Enabled'
  }
}

resource apiKeyVaultSecretsRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(keyVault.id, apiIdentity.id, keyVaultSecretsUserRoleId)
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRoleId)
    principalId: apiIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

resource ownerKeyVaultSecretsRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(keyVaultOwnerObjectId)) {
  name: guid(keyVault.id, keyVaultOwnerObjectId, keyVaultSecretsOfficerRoleId)
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsOfficerRoleId)
    principalId: keyVaultOwnerObjectId
    principalType: 'User'
  }
}

// ---------------------------------------------------------------------------
// Azure SQL: Entra-only, Basic (ADR 0008), backups kept 7 days
// ---------------------------------------------------------------------------

resource sqlServer 'Microsoft.Sql/servers@2023-08-01' = {
  name: '${namePrefix}-sql-${uniqueSuffix}'
  location: location
  properties: {
    version: '12.0'
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Enabled'
    administrators: {
      administratorType: 'ActiveDirectory'
      azureADOnlyAuthentication: true
      login: sqlAdminLogin
      principalType: 'User'
      sid: sqlAdminObjectId
      tenantId: subscription().tenantId
    }
  }
}

// Lets Azure services (the Container App) reach the server; everything else stays closed. The deploy workflow opens
// a rule for its runner only while the migrations run
resource sqlFirewallAllowAzure 'Microsoft.Sql/servers/firewallRules@2023-08-01' = {
  parent: sqlServer
  name: 'AllowAllWindowsAzureIps'
  properties: {
    startIpAddress: '0.0.0.0'
    endIpAddress: '0.0.0.0'
  }
}

resource sqlDatabase 'Microsoft.Sql/servers/databases@2023-08-01' = {
  parent: sqlServer
  name: databaseName
  location: location
  sku: {
    name: sqlSkuName
    tier: sqlSkuName == 'Basic' ? 'Basic' : 'Standard'
  }
  properties: {
    maxSizeBytes: sqlSkuName == 'Basic' ? 2147483648 : 268435456000 // 2 GiB is Basic's maximum; S0/S1 include 250 GiB
    zoneRedundant: false
    requestedBackupStorageRedundancy: 'Local'
  }
}

// Point-in-time restore for 7 days (Basic's maximum) and no long-term retention: deleted data leaves the backups
// within 30 days, as the privacy policy promises
resource sqlShortTermRetention 'Microsoft.Sql/servers/databases/backupShortTermRetentionPolicies@2023-08-01' = {
  parent: sqlDatabase
  name: 'default'
  properties: {
    retentionDays: 7
  }
}

resource sqlLongTermRetention 'Microsoft.Sql/servers/databases/backupLongTermRetentionPolicies@2023-08-01' = {
  parent: sqlDatabase
  name: 'default'
  properties: {
    weeklyRetention: 'PT0S'
    monthlyRetention: 'PT0S'
    yearlyRetention: 'PT0S'
    weekOfYear: 1
  }
}

// ---------------------------------------------------------------------------
// Blob Storage for attachments (ADR 0006): private, keyless, no soft delete so deleted means deleted
// ---------------------------------------------------------------------------

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: '${baseName}${environmentName}st${uniqueSuffix}'
  location: location
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storageAccount
  name: 'default'
  properties: {
    deleteRetentionPolicy: {
      enabled: false
    }
    containerDeleteRetentionPolicy: {
      enabled: false
    }
    isVersioningEnabled: false
  }
}

resource attachmentsContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: attachmentsContainerName
  properties: {
    publicAccess: 'None'
  }
}

resource apiBlobRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(storageAccount.id, apiIdentity.id, storageBlobDataContributorRoleId)
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataContributorRoleId)
    principalId: apiIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// ---------------------------------------------------------------------------
// Azure Maps Gen2 for the map tiles (ADR 0012), keyless: the API reads it with its managed identity
// ---------------------------------------------------------------------------

resource maps 'Microsoft.Maps/accounts@2023-06-01' = {
  name: '${namePrefix}-maps-${uniqueSuffix}'
  location: mapsLocation
  sku: {
    name: 'G2'
  }
  kind: 'Gen2'
  properties: {
    disableLocalAuth: true
  }
}

resource apiMapsReaderRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(maps.id, apiIdentity.id, azureMapsDataReaderRoleId)
  scope: maps
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', azureMapsDataReaderRoleId)
    principalId: apiIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// ---------------------------------------------------------------------------
// Service Bus Basic with the reminders queue (ADR 0005), keyless
// ---------------------------------------------------------------------------

resource serviceBus 'Microsoft.ServiceBus/namespaces@2022-10-01-preview' = {
  name: '${namePrefix}-sb-${uniqueSuffix}'
  location: location
  sku: {
    name: 'Basic'
    tier: 'Basic'
  }
  properties: {
    disableLocalAuth: true
    minimumTlsVersion: '1.2'
  }
}

resource remindersQueue 'Microsoft.ServiceBus/namespaces/queues@2022-10-01-preview' = {
  parent: serviceBus
  name: remindersQueueName
  properties: {
    // ADR 0005: delivered again up to 10 times, then dead-lettered; 14 days is Basic's longest time to live
    maxDeliveryCount: 10
    lockDuration: 'PT1M'
    defaultMessageTimeToLive: 'P14D'
    deadLetteringOnMessageExpiration: false
  }
}

resource apiQueueSenderRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(remindersQueue.id, apiIdentity.id, serviceBusDataSenderRoleId)
  scope: remindersQueue
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', serviceBusDataSenderRoleId)
    principalId: apiIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

resource apiQueueReceiverRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(remindersQueue.id, apiIdentity.id, serviceBusDataReceiverRoleId)
  scope: remindersQueue
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', serviceBusDataReceiverRoleId)
    principalId: apiIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// ---------------------------------------------------------------------------
// Container Apps: the API, always one replica (ADR 0008)
// ---------------------------------------------------------------------------

resource containerAppsEnv 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: '${namePrefix}-cae-${uniqueSuffix}'
  location: location
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logAnalytics.properties.customerId
        sharedKey: logAnalytics.listKeys().primarySharedKey
      }
    }
  }
}

var sqlConnectionString = 'Server=tcp:${sqlServer.properties.fullyQualifiedDomainName},1433;Initial Catalog=${databaseName};Authentication=Active Directory Managed Identity;User Id=${apiIdentity.properties.clientId};Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;'

// Key Vault references, only for the secrets the owner says exist: a missing secret would stop the revision
var firebaseSecrets = firebaseSecretEnabled
  ? [
      {
        name: firebaseSecretName
        keyVaultUrl: '${keyVault.properties.vaultUri}secrets/${firebaseSecretName}'
        identity: apiIdentity.id
      }
    ]
  : []

var graphSecrets = graphSecretEnabled
  ? [
      {
        name: graphSecretName
        keyVaultUrl: '${keyVault.properties.vaultUri}secrets/${graphSecretName}'
        identity: apiIdentity.id
      }
    ]
  : []

var baseEnv = [
  {
    name: 'ASPNETCORE_ENVIRONMENT'
    value: 'Production'
  }
  {
    // DefaultAzureCredential uses only the managed identity below (Peary.ServiceDefaults, RemindersSetup...)
    name: 'AZURE_TOKEN_CREDENTIALS'
    value: 'ManagedIdentityCredential'
  }
  {
    name: 'AZURE_CLIENT_ID'
    value: apiIdentity.properties.clientId
  }
  {
    name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
    value: appInsights.properties.ConnectionString
  }
  {
    name: 'ConnectionStrings__${databaseName}'
    value: sqlConnectionString
  }
  {
    name: 'ConnectionStrings__${remindersQueueName}'
    value: '${serviceBus.name}.servicebus.windows.net'
  }
  {
    name: 'ConnectionStrings__${attachmentsContainerName}'
    value: storageAccount.properties.primaryEndpoints.blob
  }
  {
    name: 'Entra__Authority'
    value: entraAuthority
  }
  {
    name: 'Entra__Audience'
    value: entraAudience
  }
  {
    // Sent as x-ms-client-id with the managed identity's token (ADR 0012)
    name: 'AzureMaps__ClientId'
    value: maps.properties.uniqueId
  }
]

var firebaseEnv = firebaseSecretEnabled
  ? [
      {
        name: 'Firebase__CredentialsPath'
        value: '${secretsMountPath}/${firebaseSecretName}.json'
      }
    ]
  : []

var graphEnv = graphSecretEnabled
  ? [
      {
        name: 'Entra__Graph__TenantId'
        value: graphTenantId
      }
      {
        name: 'Entra__Graph__ClientId'
        value: graphClientId
      }
      {
        name: 'Entra__Graph__ClientSecret'
        secretRef: graphSecretName
      }
    ]
  : []

resource apiApp 'Microsoft.App/containerApps@2024-03-01' = if (deployApi) {
  name: '${namePrefix}-api'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${apiIdentity.id}': {}
    }
  }
  properties: {
    managedEnvironmentId: containerAppsEnv.id
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        targetPort: 8080
        transport: 'auto'
        allowInsecure: false
      }
      secrets: concat(firebaseSecrets, graphSecrets)
    }
    template: {
      containers: [
        {
          name: 'peary-api'
          image: apiImage
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: concat(baseEnv, firebaseEnv, graphEnv)
          volumeMounts: firebaseSecretEnabled
            ? [
                {
                  volumeName: 'secrets'
                  mountPath: secretsMountPath
                }
              ]
            : []
          probes: [
            {
              type: 'Liveness'
              httpGet: {
                path: '/alive'
                port: 8080
              }
              initialDelaySeconds: 10
              periodSeconds: 30
            }
            {
              type: 'Readiness'
              httpGet: {
                path: '/health'
                port: 8080
              }
              initialDelaySeconds: 5
              periodSeconds: 15
            }
          ]
        }
      ]
      // Only the Firebase file is mounted; the Graph secret reaches the app as an environment variable
      volumes: firebaseSecretEnabled
        ? [
            {
              name: 'secrets'
              storageType: 'Secret'
              secrets: [
                {
                  secretRef: firebaseSecretName
                  path: '${firebaseSecretName}.json'
                }
              ]
            }
          ]
        : []
      // One replica, always: reminders must be received on time, and the background jobs (reminders repairer,
      // identity deletion, orphan sweeper) aren't written to run twice at once
      scale: {
        minReplicas: 1
        maxReplicas: 1
      }
    }
  }
  dependsOn: [
    apiKeyVaultSecretsRole
    apiBlobRole
    apiQueueSenderRole
    apiQueueReceiverRole
    apiMetricsPublisherRole
    attachmentsContainer
  ]
}

// ---------------------------------------------------------------------------
// Panel, budget and alerts
// ---------------------------------------------------------------------------

module observability './observability.bicep' = {
  name: '${namePrefix}-observability'
  params: {
    location: location
    environmentName: environmentName
    namePrefix: namePrefix
    logAnalyticsWorkspaceId: logAnalytics.id
    appInsightsId: appInsights.id
    keyVaultName: keyVault.name
    sqlDatabaseId: sqlDatabase.id
    serviceBusId: serviceBus.id
    mapsAccountId: maps.id
    apiAppId: deployApi ? apiApp.id : ''
    apiAppName: '${namePrefix}-api'
    alertEmail: alertEmail
    monthlyBudgetAmount: monthlyBudgetAmount
    budgetStartDate: budgetStartDate
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------

output apiUrl string = deployApi ? 'https://${apiApp!.properties.configuration.ingress.fqdn}' : ''
output sqlServerName string = sqlServer.name
output sqlServerFqdn string = sqlServer.properties.fullyQualifiedDomainName
output sqlDatabaseName string = sqlDatabase.name
output keyVaultName string = keyVault.name
output storageAccountName string = storageAccount.name
output serviceBusNamespace string = serviceBus.name
output mapsAccountName string = maps.name
output apiIdentityName string = apiIdentity.name
output apiIdentityClientId string = apiIdentity.properties.clientId
output dashboardPortalUrl string = observability.outputs.dashboardPortalUrl
output workbookPortalUrl string = observability.outputs.workbookPortalUrl
