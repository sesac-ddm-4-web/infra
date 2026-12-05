import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from test_render import ENV

SCRIPT = Path(__file__).resolve().with_name("deploy-service.sh")
FAKE_AWS = '''#!/usr/bin/env python3
import os, sys
from pathlib import Path
args = sys.argv[1:]
command = args[1]
with Path(os.environ["AWS_STUB_CALLS"]).open("a") as trace:
    trace.write(" ".join(args) + "\\n")
if command == "describe-services":
    if args[args.index("--query")+1] == "services[0].status":
        print(os.environ["AWS_STUB_STATUS"])
    else:
        print(os.environ["AWS_STUB_CURRENT"])
elif command == "register-task-definition":
    print("new-revision")
elif command in ("create-service", "update-service", "wait"):
    pass
else:
    sys.exit(9)
'''


class DeployTest(unittest.TestCase):
    def run_deploy(self, status, current, update_only="0"):
        with tempfile.TemporaryDirectory() as folder:
            p = Path(folder)
            aws = p / "aws"
            trace = p / "calls"
            aws.write_text(FAKE_AWS)
            aws.chmod(0o755)
            result = subprocess.run(
                ["bash", str(SCRIPT), "fargate", "postgres"], capture_output=True, text=True,
                env={
                    **os.environ, **ENV, "PATH": f"{p}:{os.environ['PATH']}",
                    "AWS_STUB_CALLS": str(trace), "AWS_STUB_STATUS": status, "AWS_STUB_CURRENT": current,
                    "ECS_UPDATE_ONLY": update_only, "ECS_CLUSTER": "lab",
                    "APP_SUBNET_IDS": "subnet-123,subnet-456", "APP_TASK_SG": "sg-a123",
                    "FARGATE_SERVICE": "app-fargate", "FARGATE_TARGET_GROUP_ARN": "target-group",
                },
            )
            return result, trace.read_text()

    def test_creates_fargate_tasks_in_private_subnets(self):
        result, trace = self.run_deploy("None", "new-revision")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--launch-type FARGATE", trace)
        self.assertIn("assignPublicIp=DISABLED", trace)
        self.assertIn("containerPort=8080", trace)

    def test_ci_does_not_register_a_revision_for_a_missing_service(self):
        result, trace = self.run_deploy("None", "new-revision", "1")
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("register-task-definition", trace)

    def test_stable_after_rollback_is_not_a_successful_release(self):
        result, trace = self.run_deploy("ACTIVE", "old-revision", "1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("wait services-stable", trace)
        self.assertIn("running old-revision", result.stderr)


if __name__ == "__main__":
    unittest.main()
