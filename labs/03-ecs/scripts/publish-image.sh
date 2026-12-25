#!/usr/bin/env bash
set -euo pipefail
: "${AWS_REGION:?Set AWS_REGION}"
: "${ECR_REPOSITORY:?Set ECR_REPOSITORY}"
root=$(cd "$(dirname "$0")/../../.." && pwd)
cd "$root"

# A SHA tag must describe the actual source in the build context.
if [[ -n "$(git status --porcelain --untracked-files=normal -- backend frontend labs/03-ecs/Dockerfile labs/03-ecs/rds-ca-bundle.crt .dockerignore)" ]]; then
  echo 'Commit application and image changes before publishing.' >&2
  exit 2
fi
sha=$(git rev-parse HEAD)
uri=$(aws ecr describe-repositories --repository-names "$ECR_REPOSITORY" --query 'repositories[0].repositoryUri' --output text)
[[ "$uri" == *.dkr.ecr."$AWS_REGION".amazonaws.com/* ]] || { echo 'Use the ECR repository in AWS_REGION.' >&2; exit 2; }

# Reuse a committed release on reruns. The repository is configured for immutable tags.
digest=''
if ! digest=$(aws ecr describe-images --repository-name "$ECR_REPOSITORY" --image-ids "imageTag=$sha" --query 'imageDetails[0].imageDigest' --output text 2>/dev/null); then
  digest=''
fi
if [[ ! "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]; then
  aws ecr get-login-password | docker login --username AWS --password-stdin "${uri%%/*}" >&2
  # Both the EC2 capacity and Fargate task practice use Linux x86_64 for consistency.
  docker build --platform linux/amd64 -f labs/03-ecs/Dockerfile \
    --build-arg "APP_REVISION=$sha" -t "$uri:$sha" . >&2
  docker push "$uri:$sha" >&2
  digest=$(aws ecr describe-images --repository-name "$ECR_REPOSITORY" --image-ids "imageTag=$sha" --query 'imageDetails[0].imageDigest' --output text)
fi
[[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]] || { echo 'Image digest could not be found.' >&2; exit 1; }
printf '%s@%s\n' "$uri" "$digest"
