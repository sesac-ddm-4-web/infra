#!/usr/bin/env bash
set -euo pipefail

: "${ECS_CLUSTER:?Set ECS_CLUSTER}"
case "${1:-}" in
  ec2) service=${EC2_SERVICE:?Set EC2_SERVICE} ;;
  fargate) service=${FARGATE_SERVICE:?Set FARGATE_SERVICE} ;;
  *) echo 'Usage: bash deploy-service.sh ec2|fargate' >&2; exit 2 ;;
esac
script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
service_args=(--cluster "$ECS_CLUSTER" --services "$service")
previous=$(aws ecs describe-services "${service_args[@]}" \
  --query "services[?status=='ACTIVE'].taskDefinition | [0]" --output text)
[[ "$previous" == arn:aws:ecs:*:task-definition/* ]] \
  || { echo 'Create the ECS Service in the console before deploying.' >&2; exit 2; }

definition=$(mktemp)
trap 'rm -f -- "$definition"' EXIT
aws ecs describe-task-definition --task-definition "$previous" --query taskDefinition --output json \
  | python3 "$script_dir/render.py" replace-image > "$definition"
revision=$(aws ecs register-task-definition --cli-input-json "file://$definition" \
  --query 'taskDefinition.taskDefinitionArn' --output text)
aws ecs update-service --cluster "$ECS_CLUSTER" --service "$service" --task-definition "$revision" \
  --query 'service.taskDefinition' --output text >&2

if ! aws ecs wait services-stable "${service_args[@]}"; then
  aws ecs describe-services "${service_args[@]}" \
    --query 'services[0].events[:5].[createdAt,message]' --output table >&2 || true
  exit 1
fi
current=$(aws ecs describe-services "${service_args[@]}" --query 'services[0].taskDefinition' --output text)
[[ "$current" == "$revision" ]] || { echo "Requested $revision but running $current" >&2; exit 1; }
printf '%s\n' "$current"
