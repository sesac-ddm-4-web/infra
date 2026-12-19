import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from render import task_definition
from test_render import ENV

SCRIPT = Path(__file__).resolve().with_name("deploy-service.sh")
PREVIOUS = "arn:aws:ecs:ap-northeast-2:123456789012:task-definition/sesac-test:1"
REVISION = PREVIOUS.replace(":1", ":2")
OLD_IMAGE = ENV["IMAGE_URI"].replace("a" * 64, "b" * 64)
OLD_TASK = task_definition("ec2", "rds", ENV | {"IMAGE_URI": OLD_IMAGE})
FAKE_AWS = '''#!/usr/bin/env python3
import os, sys
from pathlib import Path
args = sys.argv[1:]
command = args[1]
with Path(os.environ["AWS_STUB_CALLS"]).open("a") as trace:
    trace.write(" ".join(args) + "\\n")
if command == "describe-services":
    if "ACTIVE" in args[args.index("--query")+1]:
        print(os.environ["AWS_STUB_PREVIOUS"])
    else:
        print(os.environ["AWS_STUB_CURRENT"])
elif command == "describe-task-definition":
    print(os.environ["AWS_STUB_TASK"])
elif command == "register-task-definition":
    request = Path(args[args.index("--cli-input-json") + 1].removeprefix("file://"))
    Path(os.environ["AWS_STUB_REGISTERED"]).write_bytes(request.read_bytes())
    print(os.environ["AWS_STUB_REVISION"])
elif command in ("update-service", "wait"):
    pass
else:
    sys.exit(9)
'''


class DeployTest(unittest.TestCase):
    def run_deploy(self, previous, current):
        with tempfile.TemporaryDirectory() as folder:
            p = Path(folder)
            aws = p / "aws"
            trace = p / "calls"
            registered = p / "registered"
            aws.write_text(FAKE_AWS)
            aws.chmod(0o755)
            result = subprocess.run(
                ["bash", str(SCRIPT), "ec2"], capture_output=True, text=True,
                env={
                    **os.environ, "PATH": f"{p}:{os.environ['PATH']}",
                    "IMAGE_URI": ENV["IMAGE_URI"], "ECS_CLUSTER": "lab", "EC2_SERVICE": "app-ec2",
                    "AWS_STUB_CALLS": str(trace), "AWS_STUB_PREVIOUS": previous,
                    "AWS_STUB_CURRENT": current, "AWS_STUB_REVISION": REVISION,
                    "AWS_STUB_REGISTERED": str(registered),
                    "AWS_STUB_TASK": json.dumps(OLD_TASK | {"revision": 1, "taskDefinitionArn": PREVIOUS}),
                },
            )
            data = json.loads(registered.read_text()) if registered.exists() else None
            return result, trace.read_text(), data

    def test_updates_existing_ec2_service_and_preserves_rds_settings(self):
        result, trace, data = self.run_deploy(PREVIOUS, REVISION)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("update-service --cluster lab --service app-ec2", trace)
        self.assertNotIn("create-service", trace)
        self.assertEqual(result.stdout.strip(), REVISION)
        self.assertEqual(data, task_definition("ec2", "rds", ENV))

    def test_does_not_register_revision_for_missing_service(self):
        result, trace, data = self.run_deploy("None", REVISION)
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("register-task-definition", trace)
        self.assertIsNone(data)

    def test_stable_after_rollback_is_not_a_successful_release(self):
        result, trace, _ = self.run_deploy(PREVIOUS, PREVIOUS)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("wait services-stable", trace)
        self.assertIn(f"running {PREVIOUS}", result.stderr)


if __name__ == "__main__":
    unittest.main()
