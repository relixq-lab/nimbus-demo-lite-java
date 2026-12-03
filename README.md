# nimbus-demo-lite-azure (Java 21)

A **Java 21 + Terraform (`azurerm`)** Azure estate for RelixQ demos. Every application service, Azure Function, TLS server, and database seeder is written in **Java 21** (Maven) and integrated with native Azure services (**Azure Key Vault Premium**, **Azure Functions Java 21**, **Azure Database for PostgreSQL Flexible Server 16**, **Azure Storage**, **Azure Front Door**, and **User-Assigned Managed Identity**).

> All data is **synthetic**. The legacy parts are insecure on purpose. Deploy only into a dedicated demo Azure subscription and destroy the stack when you are done.

## Prerequisites
* **Java 21 (JDK 21)** & **Apache Maven 3.9+**
* **Terraform >= 1.6** & **Azure CLI (`az`)**

## Architecture

```
                         +------------------ Azure Subscription (1 region) ------------------+
 Internet ──► Azure Front Door (managed TLS) ──http:8080──► Ubuntu 24.04 Linux VM (Standard_B2s)
 Internet ──► :443  nginx TLS 1.3 ─► payment-api (Java 21)   │  docker compose:
 Internet ──► :8443 nginx 1.14 TLS 1.0/1.1 + 3DES (legacy)   │   payment-api (Temurin 21),
 Internet ──► :3306 MySQL 5.7 (legacy, optional)             │   modern-tls, legacy-core, legacy-mysql
                                                             │  + 20 GB legacy data disk (LUN 10)
 Partner ──► Azure Function App (Java 21) ─► webhook-receiver (HMAC-SHA256 + Key Vault)
 Anyone  ──► Azure Function App (Anonymous) ─► quick-export (Java 21)
             VNet 10.42.0.0/16: prod, legacy, and delegated db subnets + NSG
             PostgreSQL Flexible Server 16 (private VNet, require_secure_transport=on)
             Azure Storage (settlements Blob + paymenttokens Table)
             Azure Key Vault Premium: RSA-HSM 2048 · RSA 2048 · ECC P-256 · oct-HSM 256 (PQC-ready)
             User-Assigned Managed Identity · Azure Consumption Budget
```

## Quick Deploy

```powershell
az login
az account set --subscription "<your-subscription-id>"
Copy-Item deploy.env.example deploy.env    # edit the <-- CHANGE lines
.\deploy.ps1 -Offline preflight render-vars validate
.\deploy.ps1 deploy
.\deploy.ps1 destroy
```
