variable "region" {
  type    = string
  default = "us-east-1"
}

variable "zones" {
  description = "Three availability zones, so that losing one leaves a majority of Kafka brokers."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]
  validation {
    condition     = length(var.zones) == 3
    error_message = "Use exactly three availability zones."
  }
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "image_tag" {
  description = "Tag of the image to run, such as a commit hash. Tags cannot be overwritten in the registry."
  type        = string
}

variable "certificate_arn" {
  description = "The certificate of the internal load balancer."
  type        = string
}

variable "gateway_security_group_id" {
  description = "The gateway that authenticates clients. Nothing else can reach the API."
  type        = string
}

variable "alarm_topic_arn" {
  description = "The SNS topic that receives the alarms."
  type        = string
}
