#!/usr/bin/env python3
"""Render the two reviewable AWS inputs without connecting to AWS."""

import argparse
import ipaddress
import json
import os
import re
import sys
from pathlib import Path

LAB = Path(__file__).resolve().parents[1]
SCHEMA = LAB.parent / "01-ec2/postgres/schema.sql"
REGION = r"[a-z]{2}-[a-z]+-[0-9]+"
SECRET = rf"arn:aws:secretsmanager:{REGION}:[0-9]{{12}}:secret:[A-Za-z0-9/_+=.@-]+"
IMAGE = rf"[0-9]{{12}}\.dkr\.ecr\.{REGION}\.amazonaws\.com/[a-z0-9/._-]+@sha256:[a-f0-9]{{64}}"
PRIVATE_V4 = [ipaddress.IPv4Network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")]
RDS_HOST = r"[a-z0-9.-]+\.rds\.amazonaws\.com"


def setting(env, name, pattern=None):
    value = env.get(name, "")
    if not value or (pattern and not re.fullmatch(pattern, value)):
        raise ValueError(f"Set {name} to a valid value")
    return value


def task_definition(launch, profile, env):
    if launch not in ("ec2", "fargate"):
        raise ValueError("Launch type must be ec2 or fargate")
    if profile not in ("stateless", "postgres", "rds"):
        raise ValueError("Profile must be stateless, postgres, or rds")
    region = setting(env, "AWS_REGION", REGION)
    app = json.loads((LAB / "task-container.json").read_text())
    app["image"] = setting(env, "IMAGE_URI", IMAGE)
    app["logConfiguration"] = {
        "logDriver": "awslogs",
        "options": {
            "awslogs-group": setting(env, "LOG_GROUP", r"[A-Za-z0-9/._#-]+"),
            "awslogs-region": region,
            "awslogs-stream-prefix": "app",
        },
    }
    if profile == "postgres":
        db_label = "PostgreSQL on EC2"
        host = ipaddress.IPv4Address(setting(env, "DB_PRIVATE_IP"))
        if not any(host in block for block in PRIVATE_V4):
            raise ValueError("DB_PRIVATE_IP must be a private IPv4 address")
        jdbc_url = f"jdbc:postgresql://{host}:5432/sesac_lab?connectTimeout=3&socketTimeout=5"
    elif profile == "rds":
        db_label = "Amazon RDS"
        host = setting(env, "RDS_ENDPOINT", RDS_HOST)
        jdbc_url = (
            f"jdbc:postgresql://{host}:5432/sesac_lab?"
            "connectTimeout=3&socketTimeout=5&sslmode=verify-full&sslrootcert=/opt/rds/ca.pem"
        )
    if profile != "stateless":
        secret = setting(env, "DB_SECRET_ARN", SECRET)
        app["environment"] = [
            {"name": "SPRING_PROFILES_ACTIVE", "value": "postgres"},
            {"name": "DB_URL", "value": jdbc_url},
            {"name": "DB_LABEL", "value": db_label},
            {"name": "DB_USER", "value": "sesac_app"},
        ]
        app["secrets"] = [{"name": "DB_PASSWORD", "valueFrom": secret}]
    return {
        "family": setting(env, "TASK_FAMILY", r"[A-Za-z0-9_-]{1,255}"),
        "networkMode": "awsvpc",
        "requiresCompatibilities": [launch.upper()],
        "runtimePlatform": {"cpuArchitecture": "X86_64", "operatingSystemFamily": "LINUX"},
        "cpu": "512",
        "memory": "1024",
        "executionRoleArn": setting(env, "TASK_EXECUTION_ROLE_ARN", r"arn:aws:iam::[0-9]{12}:role/[A-Za-z0-9/_+=.@-]+"),
        "containerDefinitions": [app],
    }


def db_user_data(env):
    region = setting(env, "AWS_REGION", REGION)
    secret = setting(env, "DB_SECRET_ARN", SECRET)
    cidr = ipaddress.IPv4Network(setting(env, "VPC_CIDR"))
    if not any(cidr.subnet_of(block) for block in PRIVATE_V4) or cidr.prefixlen not in range(16, 29):
        raise ValueError("Use an RFC 1918 VPC CIDR with size /16 through /28")
    template = (LAB / "scripts/postgres-user-data.sh.in").read_text()
    for k, v in {
        "__AWS_REGION__": region, "__DB_SECRET_ARN__": secret,
        "__VPC_CIDR__": str(cidr), "__SCHEMA_SQL__": SCHEMA.read_text().strip(),
    }.items():
        template = template.replace(k, v)
    return template


def replace_image(task, image):
    if not re.fullmatch(IMAGE, image):
        raise ValueError("Set IMAGE_URI to an ECR image digest")
    # DescribeTaskDefinition includes metadata that RegisterTaskDefinition does not accept.
    metadata = {
        "taskDefinitionArn", "revision", "status", "requiresAttributes",
        "compatibilities", "registeredAt", "registeredBy", "deregisteredAt",
    }
    definition = {key: value for key, value in task.items() if key not in metadata}
    for container in definition["containerDefinitions"]:
        if container["name"] == "app":
            container["image"] = image
            return definition
    raise ValueError("The current Task Definition must contain the app container")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    t = sub.add_parser("task")
    t.add_argument("launch", choices=["ec2", "fargate"])
    t.add_argument("profile", choices=["stateless", "postgres", "rds"])
    sub.add_parser("db-user-data")
    sub.add_parser("replace-image")
    args = parser.parse_args()
    try:
        if args.cmd == "task":
            print(json.dumps(task_definition(args.launch, args.profile, os.environ), indent=2))
        elif args.cmd == "db-user-data":
            print(db_user_data(os.environ), end="")
        else:
            print(json.dumps(replace_image(json.load(sys.stdin), os.environ.get("IMAGE_URI", "")), indent=2))
    except ValueError as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
