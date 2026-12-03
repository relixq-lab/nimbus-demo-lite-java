# nimbus-demo-lite-azure: quick deploy

**Prerequisites (Windows):** JDK 21, Apache Maven 3.9+, Terraform 1.6+, and Azure CLI (`az`).

```powershell
winget install Microsoft.OpenJDK.21
winget install Apache.Maven
winget install Hashicorp.Terraform
winget install Microsoft.AzureCLI
```

## 1. Set parameters

```powershell
Copy-Item deploy.env.example deploy.env
notepad deploy.env          # edit every line marked  <-- CHANGE
```

| Parameter | Sample value | Notes |
|---|---|---|
| `AZURE_LOCATION` | `eastus` | Azure region (`eastus`, `centralindia`, `southeastasia`, etc.) |
| `AZURE_SUBSCRIPTION_ID` | `00000000-0000-0000-0000-000000000000` | **Must be your real Azure Subscription ID** |
| `OWNER_EMAIL` | `ops@example.com` | Budget alerts go here |
| `PROJECT_PREFIX` | `nimbus-demo-lite` | 3–21 lowercase chars/digits/hyphens |
| `UNIQUE_SUFFIX` | `demo2026` | 4–10 lowercase alphanumeric chars (must be globally unique) |
| `VM_SIZE` / `DB_SKU_NAME` | `Standard_B2s` / `B_Standard_B1ms` | |
| `ALLOWED_CIDR` | `0.0.0.0/0` | Prefer your own IP, e.g. `203.0.113.10/32` |
| `ENABLE_LEGACY_EXPOSURE` | `true` | Opens MySQL :3306 to `ALLOWED_CIDR` |
| `PQ_KEY_TYPE` | `oct-HSM` | Key Vault Premium quantum-resistant key type (`oct-HSM`, `RSA-HSM`, `EC-HSM`) |

## 2. Log in to Azure

```powershell
az login
az account set --subscription "<your-subscription-id>"
```

## 3. Check, deploy, use

```powershell
.\deploy.ps1 -Offline preflight render-vars validate   # no Azure calls
.\deploy.ps1 preflight                                 # verifies az subscription
.\deploy.ps1 plan                                      # builds Azure Functions zip + plans infra
.\deploy.ps1 deploy                                    # applies Terraform + saves outputs.json
.\deploy.ps1 outputs                                   # prints URLs
```

Wait about 5 minutes after apply for the Linux VM to finish starting its containers. Then:

```powershell
curl.exe -k https://<vm_public_ip>/health                     # modern API, TLS 1.3
curl.exe -k --tlsv1.0 --tls-max 1.0 https://<vm_public_ip>:8443/  # legacy TLS 1.0
curl.exe <unauthenticated_quick_export_url>                   # public Azure Function URL
```

## 4. Tear down

```powershell
.\deploy.ps1 destroy
```
