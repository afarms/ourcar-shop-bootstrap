resource "aws_db_subnet_group" "postgres" {
  name       = "ourcar-shop-postgres"
  subnet_ids = data.terraform_remote_state.network.outputs.rds_subnet_ids

  lifecycle {
    precondition {
      condition = toset(data.terraform_remote_state.network.outputs.rds_subnet_ids) == toset(
        var.rds_publicly_accessible ? data.terraform_remote_state.network.outputs.public_subnet_ids : data.terraform_remote_state.network.outputs.private_subnet_ids
      )
      error_message = "Configure o mesmo rds_publicly_accessible em 01-network e aplique a rede antes desta stack."
    }
  }
}

resource "aws_db_parameter_group" "postgres" {
  name   = "ourcar-shop-postgres16"
  family = "postgres16"

  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "immediate"
  }
}

resource "aws_db_instance" "postgres" {
  identifier = "ourcar-shop-postgres"

  engine         = "postgres"
  engine_version = "16"
  instance_class = "db.t3.micro"
  port           = 5432

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true
  kms_key_id        = aws_kms_key.rds.arn

  username                    = "postgres"
  manage_master_user_password = true

  publicly_accessible    = var.rds_publicly_accessible
  db_subnet_group_name   = aws_db_subnet_group.postgres.name
  parameter_group_name   = aws_db_parameter_group.postgres.name
  vpc_security_group_ids = [data.terraform_remote_state.network.outputs.rds_security_group_id]

  backup_retention_period = 1
  skip_final_snapshot     = true
  deletion_protection     = false
}
