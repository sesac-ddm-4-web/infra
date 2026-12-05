#!/usr/bin/env bash
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
: "${AWS_REGION:?Set AWS_REGION}"
: "${ECS_CLUSTER:?Set ECS_CLUSTER}"
: "${APP_SUBNET_IDS:?Comma-separated private app subnet IDs}"
: "${APP_TASK_SG:?Set the ECS task security group}"
[[ "$APP_SUBNET_IDS" =~ ^subnet-[a-f0-9]+(,subnet-[a-f0-9]+)*$ && "$APP_TASK_SG" =~ ^sg-[a-f0-9]+$ ]] \
  || { echo 'Check APP_SUBNET_IDS and APP_TASK_SG.' >&2; exit 2; }
launch=${1:-}
profile=${2:-}
case "$launch" in
  ec2) service=${EC2_SERVICE:?Set EC2_SERVICE}; tg=${EC2_TARGET_GROUP_ARN:?Set EC2_TARGET_GROUP_ARN} ;;
  fargate) service=${FARGATE_SERVICE:?Set FARGATE_SERVICE}; tg=${FARGATE_TARGET_GROUP_ARN:?Set FARGATE_TARGET_GROUP_ARN} ;;
  *) echo 'Usage: bash deploy-service.sh ec2|fargate stateless|postgres|rds' >&2; exit 2 ;;
esac
export TASK_FAMILY="$ECS_CLUSTER-$launch"
# This check also avoids uploading a revision when an input is malformed.
definition=$(mktemp)
trap 'rm -f "$definition"' EXIT
python3 "$lab/scripts/render.py" task "$launch" "$profile" > "$definition"

status=$(aws ecs describe-services --cluster "$ECS_CLUSTER" --services "$service" \
  --query 'services[0].status' --output text)
case "$status" in
  ACTIVE) ;;
  None|INACTIVE)
    [[ "${ECS_UPDATE_ONLY:-0}" != 1 ]] || { echo 'Create the manual lab service before using CI/CD.' >&2; exit 2; } ;;
  *) echo "Service is in state: $status (wait until it is gone or active)." >&2; exit 1 ;;
esac
arn=$(aws ecs register-task-definition --cli-input-json "file://$definition" \
  --query 'taskDefinition.taskDefinitionArn' --output text)
if [[ "$status" == ACTIVE ]]; then
  aws ecs update-service --cluster "$ECS_CLUSTER" --service "$service" --task-definition "$arn" \
    --query 'service.taskDefinition' --output text >&2
else
  aws ecs create-service --cluster "$ECS_CLUSTER" --service-name "$service" \
    --launch-type "${launch^^}" --task-definition "$arn" --desired-count 1 \
    --network-configuration "awsvpcConfiguration={subnets=[$APP_SUBNET_IDS],securityGroups=[$APP_TASK_SG],assignPublicIp=DISABLED}" \
    --load-balancers "targetGroupArn=$tg,containerName=app,containerPort=8080" \
    --health-check-grace-period-seconds 120 \
    --deployment-configuration 'minimumHealthyPercent=100,maximumPercent=200,deploymentCircuitBreaker={enable=true,rollback=true}' \
    --query 'service.serviceArn' --output text >&2
fi
if ! aws ecs wait services-stable --cluster "$ECS_CLUSTER" --services "$service"; then
  aws ecs describe-services --cluster "$ECS_CLUSTER" --services "$service" \
    --query 'services[0].events[:5].[createdAt,message]' --output table >&2 || true
  exit 1
fi
# The service can become stable after rolling back. Check the actual primary revision.
current=$(aws ecs describe-services --cluster "$ECS_CLUSTER" --services "$service" \
  --query 'services[0].taskDefinition' --output text)
[[ "$current" == "$arn" ]] || { echo "Requested $arn but running $current" >&2; exit 1; }
printf '%s\n' "$current"
