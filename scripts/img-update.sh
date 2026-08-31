# --- settings (yours) ---
REGION=us-east-1
ACCOUNT=944604148647
REPO=translate-app
ECR="$ACCOUNT.dkr.ecr.$REGION.amazonaws.com/$REPO"
STACK=prod-translate-service
CLUSTER=prod-translate-cluster

# 0) Ensure repo exists & 'latest' is mutable (no-op if already set)
aws ecr describe-repositories --region "$REGION" --repository-names "$REPO" >/dev/null 2>&1 || \
  aws ecr create-repository --region "$REGION" --repository-name "$REPO"
aws ecr put-image-tag-mutability --region "$REGION" --repository-name "$REPO" \
  --image-tag-mutability MUTABLE >/dev/null 2>&1 || true

# 1) Login to ECR
aws ecr get-login-password --region "$REGION" \
  | docker login --username AWS --password-stdin "$ACCOUNT.dkr.ecr.$REGION.amazonaws.com"

# 2) Build & push :latest (multi-arch so it runs on Fargate amd64/arm64)
docker buildx create --use --name multi 2>/dev/null || docker buildx use multi
docker buildx inspect --bootstrap >/dev/null
docker buildx build --platform linux/amd64,linux/arm64 -t "$ECR:latest" --push .

# 3) Force the ECS service to redeploy (so new tasks pull the fresh :latest)
SERVICE_ARN=$(aws cloudformation describe-stack-resources --region "$REGION" \
  --stack-name "$STACK" --logical-resource-id Service \
  --query 'StackResources[0].PhysicalResourceId' --output text)

aws ecs update-service --region "$REGION" \
  --cluster "$CLUSTER" --service "$SERVICE_ARN" --force-new-deployment

# 4) Wait for it to stabilize
aws ecs wait services-stable --region "$REGION" \
  --cluster "$CLUSTER" --services "$SERVICE_ARN"

# 5) Quick target-group health peek
TG_ARN=$(aws cloudformation describe-stacks --region "$REGION" --stack-name "$STACK" \
  --query "Stacks[0].Outputs[?OutputKey=='TargetGroupArn'].OutputValue" --output text)
aws elbv2 describe-target-health --region "$REGION" --target-group-arn "$TG_ARN" \
  --query 'TargetHealthDescriptions[].TargetHealth.State'
