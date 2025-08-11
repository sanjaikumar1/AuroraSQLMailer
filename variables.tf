variable "region" {
  description = "AWS region to deploy resources"
  type        = string
}

variable "db_user" {
  description = "Master username for the Aurora PostgreSQL database"
  type        = string
}

variable "db_password" {
  description = "Master password for the Aurora PostgreSQL database"
  type        = string
  sensitive   = true
}

variable "db_name" {
  description = "PostgreSQL Database Name"
  type        = string
}

variable "db_port" {
  description = "PostgreSQL Database port"
  type        = string
}