variable "use_emulator" {
  description = "Point the AWS provider at the local AWS Emulator instead of real AWS."
  type        = bool
  default     = false
}

variable "region" {
  description = "AWS region for every resource."
  type        = string
  default     = "us-east-1"
}

variable "github_repository" {
  description = "owner/repo allowed to assume the bedrock-github-actions role."
  type        = string
  default     = "akanwealth-labs/project-bedrock"
}

variable "budget_email" {
  description = "Address that receives the bedrock-budget 80% alert. Set it in terraform.tfvars (not committed) or TF_VAR_budget_email."
  type        = string
}

variable "cluster_version" {
  description = "EKS Kubernetes version."
  type        = string
  default     = "1.37"
}
