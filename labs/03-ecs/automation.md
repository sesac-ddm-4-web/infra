# GitHub Actions와 내 ECS Service 연결

**IAM 액세스 키**는 GitHub Actions가 내 AWS 계정에 접근할 때 쓰는 자격 증명입니다. 이미지 빌드·게시와 자동배포에 필요한 AWS CLI 명령은 GitHub 러너에서 실행됩니다.

## 1. 첫 이미지를 ECR에 게시

AWS 콘솔에서 내 비공개 ECR 저장소를 만든 뒤 시작합니다.

### 내 AWS 계정에서 배포용 키 만들기

1. **AWS 콘솔 → IAM → Users → Create user**에서 내 배포 전용 사용자를 만듭니다. 콘솔 로그인 권한은 끈 상태로 둡니다.
2. [ECR 이미지 게시 정책](iam/github-ecr-publish-permissions.json)의 `<REGION>`, `<ACCOUNT_ID>`, `<REPOSITORY>`를 내 ECR 정보로 바꿉니다. **IAM → Users → 내 배포 전용 사용자 → Permissions → Add permissions → Create inline policy → JSON**에 붙여넣고 `PublishEcrImage`로 저장합니다.
3. 방금 만든 사용자에서 **Security credentials → Create access key → Application running outside AWS**를 선택합니다. 생성 화면에 표시되는 **Access key ID**와 **Secret access key**를 다음 단계에서 내 GitHub 저장소에 등록합니다. **Secret access key**는 생성할 때만 표시됩니다. [AWS 액세스 키 발급 안내](https://docs.aws.amazon.com/IAM/latest/UserGuide/access-keys-admin-managed.html)

### 내 GitHub 저장소에 등록하기

1. **GitHub → Settings → Environments**에서 `day3-ecs`를 만들고 **Deployment branches and tags → Selected branches and tags**에 `main` 브랜치 규칙을 추가합니다.
2. 같은 화면의 **Environment secrets**에 내 AWS 계정에서 직접 발급한 키를 아래처럼 등록합니다.

   | GitHub 시크릿 이름 | AWS 발급 화면의 값 |
   |---|---|
   | `AWS_ACCESS_KEY_ID` | Access key ID |
   | `AWS_SECRET_ACCESS_KEY` | Secret access key |

3. **GitHub → Settings → Secrets and variables → Actions → Variables**에서 다음 값을 등록합니다.

| 변수 | 입력 |
|---|---|
| `AWS_REGION`, `ECR_REPOSITORY` | 로컬 `.env`의 값 |

4. **GitHub → Actions → 03 · ECS release → Run workflow**에서 브랜치 `main`, 실행 옵션 `image-only`를 선택합니다. 이 옵션은 이미지 게시만 실행합니다.
5. 실행이 성공하면 **Summary**의 `Image:`에서 `…@sha256:…`까지 복사합니다. **AWS 콘솔 → ECR → 내 저장소 → Images**에서 같은 digest가 보이면 [실습 1의 Task Definition 등록](README.md#1-내-ecr에-이미지를-올리고-ecs-on-ec2에-배포)으로 돌아갑니다.

## 2. 2B 롤링에서 자동배포 켜기

RDS에 메시지를 저장·조회한 뒤 진행합니다.

1. **ECS → Clusters → 내 클러스터 → Services → 내 EC2 Service**를 열고 상세 화면에서 실제 **서비스 이름**과 **Service ARN**을 복사합니다. 로컬 `.env`의 `EC2_SERVICE`에도 이 서비스 이름을 넣습니다.
2. [ECS 배포 정책](iam/github-release-permissions.json)의 `<EC2_SERVICE_ARN>`에는 복사한 Service ARN 전체를, `<TASK_EXECUTION_ROLE_ARN>`에는 `.env`의 `TASK_EXECUTION_ROLE_ARN` 값을 넣습니다. 이미지 게시 때 만든 IAM 사용자의 **Permissions → Add permissions → Create inline policy → JSON**에 붙여넣고 `DeployEcsService`로 저장합니다.
3. **GitHub Actions Variables**에서 `ECS_CLUSTER`와 `EC2_SERVICE`를 콘솔에서 확인한 실제 이름으로 등록하고 `ECS_LAB_DEPLOY_ENABLED=true`를 추가합니다. [롤링 관찰](rolling.md)에서 `main`의 앱 변경으로 자동배포를 시작합니다.

## 3 이후 · 자동배포 대상을 Fargate로 변경

1. 실습 3에서 Fargate의 화면과 RDS 메시지를 확인한 뒤, **ECS → 내 클러스터 → Services → 내 Fargate Service**의 상세 화면에서 서비스 이름과 **Service ARN**을 복사합니다.
2. IAM 사용자의 `DeployEcsService` 정책을 열고, `ecs:DescribeServices`와 `ecs:UpdateService` 항목의 `Resource` 목록에 Fargate Service ARN을 추가합니다.
3. **GitHub Actions Variables**의 `FARGATE_SERVICE`에 실제 서비스 이름을 넣고 `ECS_RELEASE_TARGET=fargate`를 추가합니다. 다음 `main` 변경부터 Fargate Service가 갱신됩니다. **Run workflow → main**에서는 두 Service 중 대상을 직접 고를 수 있습니다.

**이어서 진행** · [4 Terraform 모의 계획 실행](README.md#4-terraform-모의-계획-비교--전원)
