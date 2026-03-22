#!/bin/bash
set -e

# === Configuration ===
RESOURCE_GROUP="oref-alerts-rg"
LOCATION="israelcentral"
ACR_NAME="orefalertsacr"          # must be globally unique, lowercase, no dashes
APP_ENV="oref-alerts-env"
APP_NAME="oref-alerts-app"
IMAGE_NAME="oref-alerts"

echo "=== Deploying to Azure Israel Central ==="
echo ""

# 1. Check Azure CLI login
echo "[1/7] Checking Azure login..."
az account show > /dev/null 2>&1 || { echo "Not logged in. Run: az login"; exit 1; }
echo "  Logged in as: $(az account show --query user.name -o tsv)"

# 2. Create resource group
echo "[2/7] Creating resource group..."
az group create --name "$RESOURCE_GROUP" --location "$LOCATION" -o none

# 3. Create Azure Container Registry
echo "[3/7] Creating container registry..."
az acr create --resource-group "$RESOURCE_GROUP" --name "$ACR_NAME" --sku Basic --location "$LOCATION" -o none
az acr login --name "$ACR_NAME"

# 4. Build & push Docker image
echo "[4/7] Building and pushing Docker image..."
az acr build --registry "$ACR_NAME" --image "$IMAGE_NAME:latest" --file Dockerfile .

# 5. Create Container Apps environment
echo "[5/7] Creating Container Apps environment..."
az containerapp env create \
  --name "$APP_ENV" \
  --resource-group "$RESOURCE_GROUP" \
  --location "$LOCATION" \
  -o none 2>/dev/null || echo "  (environment already exists)"

# 6. Deploy Container App
echo "[6/7] Deploying container app..."
ACR_LOGIN_SERVER=$(az acr show --name "$ACR_NAME" --query loginServer -o tsv)
ACR_PASSWORD=$(az acr credential show --name "$ACR_NAME" --query "passwords[0].value" -o tsv)

az containerapp create \
  --name "$APP_NAME" \
  --resource-group "$RESOURCE_GROUP" \
  --environment "$APP_ENV" \
  --image "$ACR_LOGIN_SERVER/$IMAGE_NAME:latest" \
  --registry-server "$ACR_LOGIN_SERVER" \
  --registry-username "$ACR_NAME" \
  --registry-password "$ACR_PASSWORD" \
  --target-port 3000 \
  --ingress external \
  --min-replicas 1 \
  --max-replicas 1 \
  --cpu 0.5 \
  --memory 1.0Gi \
  --env-vars "NODE_ENV=production" "ANTHROPIC_API_KEY=secretref:anthropic-key" \
  -o none 2>/dev/null || \
az containerapp update \
  --name "$APP_NAME" \
  --resource-group "$RESOURCE_GROUP" \
  --image "$ACR_LOGIN_SERVER/$IMAGE_NAME:latest" \
  -o none

# 7. Get the URL
echo "[7/7] Getting app URL..."
APP_URL=$(az containerapp show --name "$APP_NAME" --resource-group "$RESOURCE_GROUP" --query "properties.configuration.ingress.fqdn" -o tsv)
echo ""
echo "=== Deployment Complete ==="
echo "App URL: https://$APP_URL"
echo "Alerts API: https://$APP_URL/api/alerts"
echo "Alerts Stream: https://$APP_URL/api/alerts/stream"
echo ""
echo "To set the Anthropic API key:"
echo "  az containerapp secret set --name $APP_NAME --resource-group $RESOURCE_GROUP --secrets anthropic-key=YOUR_KEY"
echo ""
echo "To view logs:"
echo "  az containerapp logs show --name $APP_NAME --resource-group $RESOURCE_GROUP --follow"
