variable "region" {
  type    = string
  default = "us-east-1"
}

variable "github_repo" {
  description = "owner/name of the repo whose main branch may deploy"
  type        = string
  default     = "yuz191/aws-cloud-engineer-journey"
}

variable "github_oidc_provider_arn" {
  description = "ARN of an existing GitHub OIDC provider. Leave empty to create one."
  type        = string
  default     = ""
}

variable "alert_email" {
  description = "Email for alarm notifications. Leave empty to skip the subscription."
  type        = string
  default     = ""
}

variable "desired_count" {
  description = "Tasks in the live service. Two, so there is one per AZ."
  type        = number
  default     = 2
}
