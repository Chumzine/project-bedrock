variable "use_emulator" {
  type    = bool
  default = false
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "student_id" {
  type    = string
  default = "bar0260279"
}

variable "alert_email" {
  type        = string
  description = "Email for budget alerts"
  default     = "chumzine@gmail.com"
}

variable "github_repo" {
  type        = string
  description = "GitHub repo as owner/name, used in the OIDC trust policy"
  default     = "Chumzine/project-bedrock"
}
