variable "project_prefix" {
  description = "Name prefix for every resource (lowercase letters, digits, hyphens)."
  type        = string
  default     = "nimbus-demo-lite"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.project_prefix))
    error_message = "project_prefix must be 3-21 chars: lowercase letters, digits, hyphens."
  }
}

variable "azure_location" {
  description = "Azure region to deploy into (e.g., eastus, southeastasia, centralindia)."
  type        = string
  default     = "eastus"
}

variable "azure_subscription_id" {
  description = "Expected Azure Subscription ID. Empty = no check (validate only)."
  type        = string
  default     = ""
}

variable "owner_email" {
  description = "Email that receives Azure Consumption Budget alerts."
  type        = string
  default     = "ops@example.com"
}

variable "unique_suffix" {
  description = "Globally unique alphanumeric suffix (4-10 lowercase chars/digits) for Key Vault, Storage Account, and Function App."
  type        = string
  default     = "demo2026"

  validation {
    condition     = can(regex("^[a-z0-9]{4,10}$", var.unique_suffix))
    error_message = "unique_suffix must be 4-10 lowercase alphanumeric characters."
  }
}

variable "vm_size" {
  description = "Azure Linux VM size for the single demo host."
  type        = string
  default     = "Standard_B2ps_v2"
}

variable "db_sku_name" {
  description = "Azure Database for PostgreSQL Flexible Server SKU."
  type        = string
  default     = "B_Standard_B1ms"
}

variable "enable_budget" {
  description = "Create an Azure Consumption Budget that emails owner_email."
  type        = bool
  default     = true
}

variable "monthly_budget_usd" {
  description = "Monthly budget limit in USD."
  type        = number
  default     = 50
}

variable "allowed_cidr" {
  description = "CIDR allowed to reach the demo host ports (443, 8443, 3306). Use your IP/32 or 0.0.0.0/0."
  type        = string
  default     = "0.0.0.0/0"

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0))
    error_message = "allowed_cidr must be a valid IPv4 CIDR, e.g. 203.0.113.10/32."
  }
}

variable "enable_legacy_exposure" {
  description = "Expose the legacy MySQL container on :3306 to allowed_cidr (intentional finding)."
  type        = bool
  default     = true
}

variable "pq_key_type" {
  description = "Key type for the quantum-resistant/PQC-ready Key Vault Premium HSM key: oct-HSM (AES-KW PQC preview) | RSA-HSM | EC-HSM."
  type        = string
  default     = "oct-HSM"

  validation {
    condition     = contains(["oct-HSM", "RSA-HSM", "EC-HSM"], var.pq_key_type)
    error_message = "pq_key_type must be oct-HSM, RSA-HSM, or EC-HSM."
  }
}

variable "vnet_cidr" {
  description = "Virtual Network CIDR block."
  type        = string
  default     = "10.42.0.0/16"
}

variable "apps_dir" {
  description = "Path to the apps/ folder. Empty = ../apps relative to this stack."
  type        = string
  default     = ""
}

variable "artifacts_dir" {
  description = "Folder for generated Function App zip files. Empty = <stack>/.artifacts."
  type        = string
  default     = ""
}
