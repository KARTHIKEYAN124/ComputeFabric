variable "github_repo_url" {
  type = string
  validation {
    condition     = can(regex("^https://github.com/[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$", var.github_repo_url))
    error_message = "Use the HTTPS GitHub repository URL."
  }
}
variable "github_runner_token" {
  type      = string
  sensitive = true
}
