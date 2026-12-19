resource "aws_db_subnet_group" "postgres" {
  name       = "${var.name}-postgres"
  subnet_ids = [for sn in aws_subnet.app : sn.id]
}

resource "aws_db_instance" "postgres" {
  identifier                  = "${var.name}-postgres"
  engine                      = "postgres"
  engine_version              = "16"
  instance_class              = var.rds_instance_class
  allocated_storage           = 20
  storage_type                = "gp3"
  storage_encrypted           = true
  db_name                     = "sesac_lab"
  username                    = "sesac_admin"
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.postgres.name
  vpc_security_group_ids = [aws_security_group.tier["db"].id]
  port                   = 5432
  publicly_accessible    = false
  multi_az               = false

  backup_retention_period    = 1
  auto_minor_version_upgrade = true
  # Disposable lab only; retain snapshots for environments with real data.
  skip_final_snapshot      = true
  delete_automated_backups = true
  deletion_protection      = false

  depends_on = [aws_route_table_association.app]
}
