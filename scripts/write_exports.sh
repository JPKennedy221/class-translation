#!/usr/bin/env bash
set -euo pipefail

# Inputs from env (Make will pass them in)
REGION="${REGION:-us-east-1}"
DNS="${ALB_DNS_NAME:-}"
SG="${ALB_SG_ID:-}"
SVC_DIR="${SVC_DIR:-.}"

ENV_NAME="${ENV:-}"
ACCOUNT_ID="${ACCOUNT_ID:-}"
VPC_ID="${VPC_ID:-}"
PUB1="${PUBLIC_SUBNET1_ID:-}"
PUB2="${PUBLIC_SUBNET2_ID:-}"
ALB_HOSTED_ZONE_ID="${ALB_HOSTED_ZONE_ID:-}"
HOSTNAME="${HOSTNAME:-}"
ECR_URI="${ECR_URI:-}"
IMAGE_URI="${IMAGE_URI:-}"
CPU_UNITS="${CPU_UNITS:-}"
MEM_MIB="${MEM_MIB:-}"
DESIRED_COUNT="${DESIRED_COUNT:-}"
CONTAINER_PORT="${CONTAINER_PORT:-}"
AZ_SPEECH_PARAM="${AZ_SPEECH_PARAM:-}"
AZ_SPEECH_REGION="${AZ_SPEECH_REGION:-}"
LARN="${HTTPS_LISTENER_ARN:-}"

req() { local v="$1" n="$2"; if [[ -z "$v" || "$v" == "None" ]]; then echo "❌ Missing $n"; exit 1; fi; }

# --- Resolve ALB ARN (LBARN) from DNS or SG if needed ---
LBARN=""
if [[ -n "$DNS" ]]; then
  LBARN="$(aws --region "$REGION" elbv2 describe-load-balancers \
    --query "LoadBalancers[?DNSName=='${DNS}' || DNSName=='dualstack.${DNS}' || contains(DNSName, '${DNS}')].LoadBalancerArn" \
    --output text 2>/dev/null | head -n1 || true)"
  if [[ -z "$LBARN" ]]; then
    ALB_NAME="${DNS%%.*}"
    LBARN="$(aws --region "$REGION" elbv2 describe-load-balancers --names "$ALB_NAME" \
      --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null | head -n1 || true)"
  fi
fi
if [[ -z "$LBARN" && -n "$SG" ]]; then
  LBARN="$(aws --region "$REGION" elbv2 describe-load-balancers \
    --query "LoadBalancers[?contains(SecurityGroups, \`${SG}\`)].LoadBalancerArn" \
    --output text 2>/dev/null | head -n1 || true)"
fi

# --- Resolve HTTPS listener ARN if not provided ---
if [[ -z "$LARN" && -n "$LBARN" ]]; then
  LARN="$(aws --region "$REGION" elbv2 describe-listeners \
    --load-balancer-arn "$LBARN" \
    --query 'Listeners[?Port==`443`].ListenerArn' --output text 2>/dev/null | head -n1 || true)"
  if [[ -z "$LARN" ]]; then
    LARN="$(aws --region "$REGION" elbv2 describe-listeners \
      --load-balancer-arn "$LBARN" \
      --query 'Listeners[?Protocol==`HTTPS`].ListenerArn' --output text 2>/dev/null | head -n1 || true)"
  fi
fi
req "$LARN" "HTTPS_LISTENER_ARN (could not resolve from ALB DNS/SG)"

# --- Require other values before writing ---
req "$ENV_NAME" ENV
req "$REGION" REGION
req "$ACCOUNT_ID" ACCOUNT_ID
req "$VPC_ID" VPC_ID
req "$PUB1" PUBLIC_SUBNET1_ID
req "$PUB2" PUBLIC_SUBNET2_ID
req "$SG" ALB_SG_ID
req "$DNS" ALB_DNS_NAME
req "$ALB_HOSTED_ZONE_ID" ALB_HOSTED_ZONE_ID
req "$HOSTNAME" HOSTNAME
req "$ECR_URI" ECR_URI
req "$IMAGE_URI" IMAGE_URI
req "$CPU_UNITS" CPU_UNITS
req "$MEM_MIB" MEM_MIB
req "$DESIRED_COUNT" DESIRED_COUNT
req "$CONTAINER_PORT" CONTAINER_PORT
req "$AZ_SPEECH_PARAM" AZ_SPEECH_PARAM
req "$AZ_SPEECH_REGION" AZ_SPEECH_REGION

# --- Write .exports.env atomically with private perms ---
umask 077
tmp="$(mktemp)"
cat > "$tmp" <<EOF
ENV=$ENV_NAME
REGION=$REGION
ACCOUNT_ID=$ACCOUNT_ID
VPC_ID=$VPC_ID
PUBLIC_SUBNET1_ID=$PUB1
PUBLIC_SUBNET2_ID=$PUB2
ALB_SG_ID=$SG
ALB_DNS_NAME=$DNS
ALB_HOSTED_ZONE_ID=$ALB_HOSTED_ZONE_ID
HTTPS_LISTENER_ARN=$LARN
HOSTNAME=$HOSTNAME
ECR_URI=$ECR_URI
IMAGE_URI=$IMAGE_URI
CPU_UNITS=$CPU_UNITS
MEM_MIB=$MEM_MIB
DESIRED_COUNT=$DESIRED_COUNT
CONTAINER_PORT=$CONTAINER_PORT
AZ_SPEECH_PARAM=$AZ_SPEECH_PARAM
AZ_SPEECH_REGION=$AZ_SPEECH_REGION
EOF
mv "$tmp" "$SVC_DIR/.exports.env"
echo "✅ Wrote $SVC_DIR/.exports.env"