provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "ourcar-shop"
      ManagedBy   = "terraform"
      Environment = var.environment
    }
  }
}
