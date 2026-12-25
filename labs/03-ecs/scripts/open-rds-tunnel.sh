#!/usr/bin/env bash
set -euo pipefail
: "${AWS_REGION:?Set AWS_REGION}"
: "${RDS_ENDPOINT:?Set the RDS DNS endpoint}"
: "${SSM_HOST_ID:?Set the managed ECS host instance ID}"
local_port=${LOCAL_DB_PORT:-15432}

parameters=$(python3 - "$RDS_ENDPOINT" "$local_port" <<'PY'
import json, re, sys
host, port = sys.argv[1:]
if not re.fullmatch(r'[a-z0-9.-]+\.rds\.amazonaws\.com', host) or not port.isdecimal() or not 1024 <= int(port) <= 65535:
    sys.exit("Use an RDS DNS endpoint and a local TCP port from 1024 to 65535.")
print(json.dumps({"host": [host], "portNumber": ["5432"], "localPortNumber": [port]}))
PY
)
exec aws ssm start-session --target "$SSM_HOST_ID" \
  --document-name AWS-StartPortForwardingSessionToRemoteHost --parameters "$parameters"
