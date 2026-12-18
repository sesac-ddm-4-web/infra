# GitHub Actions와 내 ECS Service 연결

**IAM 액세스 키**는 GitHub Actions가 배정받은 AWS 계정에 접근할 때 쓰는 자격 증명입니다. 강사가 준비한 Day 3 키를 GitHub 환경에 등록합니다. 이미지 빌드·게시와 자동배포에 필요한 AWS CLI 명령은 GitHub 러너에서 실행됩니다.

## 1. 첫 이미지를 ECR에 게시

AWS 콘솔에서 내 비공개 ECR 저장소를 만든 뒤 시작합니다.

1. **GitHub → Settings → Environments**에서 `day3-ecs`를 만들고 **Deployment branches and tags → Selected branches and tags**에 `main` 브랜치 규칙을 추가합니다.
2. 같은 화면의 **Environment secrets**에 배정받은 액세스 키 ID를 `AWS_ACCESS_KEY_ID`, 시크릿 액세스 키를 `AWS_SECRET_ACCESS_KEY`로 등록합니다.
3. **GitHub → Settings → Secrets and variables → Actions → Variables**에서 다음 값을 등록합니다.

| 변수 | 입력 |
|---|---|
| `AWS_REGION`, `ECR_REPOSITORY` | 로컬 `.env`의 값 |

4. **GitHub → Actions → 03 · ECS release → Run workflow**에서 브랜치 `main`, 실행 옵션 `image-only`를 선택합니다. 이 옵션은 이미지 게시만 실행합니다.
5. 실행이 성공하면 **Summary**의 `Image:`에서 `…@sha256:…`까지 복사합니다. **AWS 콘솔 → ECR → 내 저장소 → Images**에서 같은 digest가 보이면 [실습 1의 Task Definition 등록](README.md#1-내-ecr에-이미지를-올리고-ecs-on-ec2에-배포)으로 돌아갑니다.

## 2. 2B 롤링에서 자동배포 켜기

RDS에 메시지를 저장·조회한 뒤 **GitHub Actions Variables**에 로컬 `.env`의 `ECS_CLUSTER`, `EC2_SERVICE`를 등록하고 `ECS_LAB_DEPLOY_ENABLED=true`를 추가합니다. [롤링 관찰](rolling.md)에서 `main`의 앱 변경으로 자동배포를 시작합니다.

## 3 이후 · 자동배포 대상을 Fargate로 변경

3에서 Fargate의 화면과 RDS 메시지를 확인한 뒤 **GitHub Actions Variables**에 `FARGATE_SERVICE`와 `ECS_RELEASE_TARGET=fargate`를 추가합니다. 다음 `main` 변경부터 같은 키와 워크플로로 Fargate Service가 갱신됩니다. **Run workflow → main**에서는 두 Service 중 대상을 직접 고를 수 있습니다.

**이어서 진행** · [4 Terraform 모의 계획 실행](README.md#4-terraform-모의-계획-비교--전원)
