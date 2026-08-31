# --- settings ---
REGION=us-east-1
ACCOUNT=944604148647
REPO=translate-app
ECR="$ACCOUNT.dkr.ecr.$REGION.amazonaws.com/$REPO"

# 1) Ensure the repo exists (no-op if it already does)
aws ecr describe-repositories --region "$REGION" --repository-names "$REPO" >/dev/null 2>&1 || \
  aws ecr create-repository --region "$REGION" --repository-name "$REPO"

# (optional) allow overwriting the 'latest' tag
aws ecr put-image-tag-mutability --region "$REGION" --repository-name "$REPO" --image-tag-mutability MUTABLE >/dev/null 2>&1 || true

# 2) Log in to ECR
aws ecr get-login-password --region "$REGION" \
  | docker login --username AWS --password-stdin "$ACCOUNT.dkr.ecr.$REGION.amazonaws.com"

# 3) Build & push multi-arch image as :latest
docker buildx create --use --name multi 2>/dev/null || docker buildx use multi
docker buildx inspect --bootstrap >/dev/null
docker buildx build --platform linux/amd64,linux/arm64 -t "$ECR:latest" --push .

# 4) (optional) verify the manifest lists both archs
# docker manifest inspect "$ECR:latest" | jq '.manifests[].platform'

# 5) Update your deploy to use :latest (if you want)
sed -i.bak "s|^IMAGE_URI=.*|IMAGE_URI=$ECR:latest|" /Users/jamespkennedy/class-translation/.exports.env

# 6) Deploy
make deploy