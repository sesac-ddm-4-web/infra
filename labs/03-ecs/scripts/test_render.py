import subprocess
import unittest

from render import db_user_data, task_definition

ENV = {
    "AWS_REGION": "ap-northeast-2",
    "IMAGE_URI": f"123456789012.dkr.ecr.ap-northeast-2.amazonaws.com/test@sha256:{'a' * 64}",
    "LOG_GROUP": "/sesac/day3/test",
    "TASK_FAMILY": "sesac-test",
    "TASK_EXECUTION_ROLE_ARN": "arn:aws:iam::123456789012:role/sesac-test",
    "DB_PRIVATE_IP": "10.60.32.50",
    "RDS_ENDPOINT": "sesac-test.abcdef.ap-northeast-2.rds.amazonaws.com",
    "DB_SECRET_ARN": "arn:aws:secretsmanager:ap-northeast-2:123456789012:secret:sesac-test-ABC123",
    "VPC_CIDR": "10.60.0.0/16",
}


class RenderTest(unittest.TestCase):
    def test_stateless_ec2_can_run_before_database_provisioning(self):
        task = task_definition("ec2", "stateless", {
            k: v for k, v in ENV.items() if not k.startswith("DB_")
        })
        self.assertEqual(task["requiresCompatibilities"], ["EC2"])
        self.assertEqual(task["networkMode"], "awsvpc")
        app = task["containerDefinitions"][0]
        self.assertEqual(app["portMappings"][0]["containerPort"], 8080)
        self.assertNotIn("secrets", app)
        self.assertNotIn("environment", app)

    def test_fargate_uses_same_rds_image_and_credentials_as_ec2(self):
        ec2 = task_definition("ec2", "rds", ENV)
        fargate = task_definition("fargate", "rds", ENV)
        self.assertEqual(fargate["requiresCompatibilities"], ["FARGATE"])
        self.assertEqual(fargate["containerDefinitions"], ec2["containerDefinitions"])
        app = fargate["containerDefinitions"][0]
        env = {entry["name"]: entry["value"] for entry in app["environment"]}
        self.assertIn(f'{ENV["RDS_ENDPOINT"]}:5432/sesac_lab', env["DB_URL"])
        self.assertIn("sslmode=verify-full&sslrootcert=/opt/rds/ca.pem", env["DB_URL"])
        self.assertEqual(env["DB_LABEL"], "Amazon RDS")
        self.assertNotIn("DB_PASSWORD", env)
        self.assertEqual(app["secrets"], [{"name": "DB_PASSWORD", "valueFrom": ENV["DB_SECRET_ARN"]}])
        self.assertEqual((fargate["cpu"], fargate["memory"]), ("512", "1024"))

    def test_ec2_db_keeps_its_private_ip_and_rds_requires_a_hostname(self):
        app = task_definition("ec2", "postgres", ENV)["containerDefinitions"][0]
        env = {entry["name"]: entry["value"] for entry in app["environment"]}
        self.assertIn("10.60.32.50:5432/sesac_lab", env["DB_URL"])
        self.assertNotIn("sslrootcert", env["DB_URL"])
        self.assertEqual(env["DB_LABEL"], "PostgreSQL on EC2")
        with self.assertRaises(ValueError):
            task_definition("ec2", "rds", ENV | {"RDS_ENDPOINT": "10.60.32.50"})

    def test_rejects_floating_tags_and_public_db_endpoints(self):
        for changes in ({"IMAGE_URI": ENV["IMAGE_URI"].split("@")[0] + ":latest"}, {"DB_PRIVATE_IP": "8.8.8.8"}):
            with self.assertRaises(ValueError):
                task_definition("ec2", "postgres", ENV | changes)

    def test_bootstrap_reuses_the_schema_and_is_valid_shell(self):
        script = db_user_data(ENV)
        self.assertNotIn("__SCHEMA_SQL__", script)
        self.assertIn("CREATE TABLE IF NOT EXISTS public.infra_messages", script)
        self.assertIn("get-secret-value", script)
        self.assertIn("10.60.0.0/16", script)
        subprocess.run(["bash", "-n"], input=script, text=True, check=True)
