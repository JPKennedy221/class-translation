# ===============================
# translate.sote-partners.com — Makefile (safe v2)
# Place in: /Users/jamespkennedy/class-translation/Makefile
# n8n infra at: /Users/jamespkennedy/nudge/infra
# ===============================

# -------- Paths --------
N8N_DIR ?= /Users/jamespkennedy/nudge/infra
SVC_DIR ?= /Users/jamespkennedy/class-translation

SVC_TEMPLATE ?= $(SVC_DIR)/translate-service.yaml
DNS_TEMPLATE ?= $(N8N_DIR)/n8n-dns.yaml
BUILD_CONTEXT ?= $(SVC_DIR)

SVC_DIR ?= /Users/jamespkennedy/class-translation

# Load saved values (created by `make exports`)
-include $(SVC_DIR)/.exports.env

# Export all variables to the shell so AWS CLI sees REGION, etc.
.EXPORT_ALL_VARIABLES:
SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c

# Keep AWS as a *recursive* var so REGION from .exports.env is used at run-time
AWS = aws $(if $(PROFILE),--profile $(PROFILE),) --region $(REGION)

# -------- AWS / env --------
ENV      ?= prod
REGION   ?= us-east-1
PROFILE  ?=
AWS      := aws $(if $(PROFILE),--profile $(PROFILE),) --region $(REGION)

# Try to autodetect an n8n stack if not provided
N8N_STACK ?= $(shell $(AWS) cloudformation describe-stacks --query "Stacks[?contains(StackName, \`-n8n\`)].StackName" --output text 2>/dev/null | head -n 1)

SVC_STACK ?= $(ENV)-translate-service
DNS_STACK ?= $(ENV)-translate-dns

HOSTNAME  ?= translate.sote-partners.com

# Container / ECR
ECR_REPO_NAME ?= translate-app
IMAGE_TAG     ?= latest
IMAGE_LOCAL   ?= $(ECR_REPO_NAME):$(IMAGE_TAG)

# App secrets/params
AZ_SPEECH_PARAM  ?= /translate/az_speech_key
AZ_SPEECH_REGION ?= eastus

# Task sizing
CPU_UNITS     ?= 256
MEM_MIB       ?= 512
DESIRED_COUNT ?= 2
CONTAINER_PORT?= 3000

# -------- Export/Output keys from n8n stack --------
EXPORT_PREFIX                    = $(ENV)-n8n-
EXPORT_VPC_ID_SUFFIX             ?= VpcId
EXPORT_PUB_SUBNET1_SUFFIX        ?= PublicSubnet1Id
EXPORT_PUB_SUBNET2_SUFFIX        ?= PublicSubnet2Id
EXPORT_ALB_SG_ID_SUFFIX          ?= AlbSgId
EXPORT_ALB_DNS_NAME_SUFFIX       ?= AlbDnsName
EXPORT_ALB_HOSTED_ZONE_ID_SUFFIX ?= AlbHostedZoneId
EXPORT_HTTPS_LISTENER_ARN_SUFFIX ?= HttpsListenerArn

# ---------- Helpers ----------
# Get CFN export value by fully-qualified export name
get_export = $(shell $(AWS) cloudformation list-exports 2>/dev/null \
	| jq -r '.Exports[] | select(.Name=="$(1)") | .Value' 2>/dev/null)

# Get CFN output value by OutputKey (from the given stack)
get_output = $(shell $(AWS) cloudformation describe-stacks --stack-name "$(1)" 1>/dev/null 2>/dev/null \
	|| true; $(AWS) cloudformation describe-stacks --stack-name "$(1)" 2>/dev/null \
	| jq -r '.Stacks[0].Outputs[]? | select(.OutputKey=="$(2)") | .OutputValue' 2>/dev/null)

# Resolve infra values lazily (evaluated when referenced)
VPC_ID             = $(or $(call get_export,$(EXPORT_PREFIX)$(EXPORT_VPC_ID_SUFFIX)),$(call get_output,$(N8N_STACK),$(EXPORT_VPC_ID_SUFFIX)))
PUBLIC_SUBNET1_ID  = $(or $(call get_export,$(EXPORT_PREFIX)$(EXPORT_PUB_SUBNET1_SUFFIX)),$(call get_output,$(N8N_STACK),$(EXPORT_PUB_SUBNET1_SUFFIX)))
PUBLIC_SUBNET2_ID  = $(or $(call get_export,$(EXPORT_PREFIX)$(EXPORT_PUB_SUBNET2_SUFFIX)),$(call get_output,$(N8N_STACK),$(EXPORT_PUB_SUBNET2_SUFFIX)))
ALB_SG_ID          = $(or $(call get_export,$(EXPORT_PREFIX)$(EXPORT_ALB_SG_ID_SUFFIX)),$(call get_output,$(N8N_STACK),$(EXPORT_ALB_SG_ID_SUFFIX)))
ALB_DNS_NAME       = $(or $(call get_export,$(EXPORT_PREFIX)$(EXPORT_ALB_DNS_NAME_SUFFIX)),$(call get_output,$(N8N_STACK),$(EXPORT_ALB_DNS_NAME_SUFFIX)))
ALB_HOSTED_ZONE_ID = $(or $(call get_export,$(EXPORT_PREFIX)$(EXPORT_ALB_HOSTED_ZONE_ID_SUFFIX)),$(call get_output,$(N8N_STACK),$(EXPORT_ALB_HOSTED_ZONE_ID_SUFFIX)))
HTTPS_LISTENER_ARN = $(or $(call get_export,$(EXPORT_PREFIX)$(EXPORT_HTTPS_LISTENER_ARN_SUFFIX)),$(call get_output,$(N8N_STACK),$(EXPORT_HTTPS_LISTENER_ARN_SUFFIX)))

ACCOUNT_ID = $(shell $(AWS) sts get-caller-identity --query Account --output text 2>/dev/null)
ECR_URI    = $(ACCOUNT_ID).dkr.ecr.$(REGION).amazonaws.com/$(ECR_REPO_NAME)
IMAGE_URI  = $(ECR_URI):$(IMAGE_TAG)

# Require a var at runtime (nice error text)
define req
	@if [ -z "$($(1))" ]; then \
		echo "❌ Missing $(1)."; \
		echo "   Hint: If auto-detect fails, run: make <target> N8N_STACK=<your-n8n-stack-name>"; \
		exit 1; \
	fi
endef

# ===============================
# Diagnostics
# ===============================

.PHONY: info
info:
	@echo "----- Paths -----"
	@echo "N8N_DIR            : $(N8N_DIR)"
	@echo "SVC_DIR            : $(SVC_DIR)"
	@echo "SVC_TEMPLATE       : $(SVC_TEMPLATE)"
	@echo "DNS_TEMPLATE       : $(DNS_TEMPLATE)"
	@echo
	@echo "----- Env / AWS -----"
	@echo "ENV                 : $(ENV)"
	@echo "REGION              : $(REGION)"
	@echo "PROFILE             : $(PROFILE)"
	@echo "ACCOUNT_ID          : $(ACCOUNT_ID)"
	@echo
	@echo "----- Stacks -----"
	@echo "N8N_STACK           : $(if $(N8N_STACK),$(N8N_STACK),<not detected>)"
	@echo "SVC_STACK           : $(SVC_STACK)"
	@echo "DNS_STACK           : $(DNS_STACK)"
	@echo
	@echo "----- n8n (resolved values) -----"
	@echo "VPC_ID              : $(VPC_ID)"
	@echo "PUBLIC_SUBNET1_ID   : $(PUBLIC_SUBNET1_ID)"
	@echo "PUBLIC_SUBNET2_ID   : $(PUBLIC_SUBNET2_ID)"
	@echo "ALB_SG_ID           : $(ALB_SG_ID)"
	@echo "ALB_DNS_NAME        : $(ALB_DNS_NAME)"
	@echo "ALB_HOSTED_ZONE_ID  : $(ALB_HOSTED_ZONE_ID)"
	@LARN="$(HTTPS_LISTENER_ARN)"; \
	if [ -z "$$LARN" ]; then \
	  LBARN_DNS=`$(AWS) elbv2 describe-load-balancers --query "LoadBalancers[?DNSName=='$(ALB_DNS_NAME)'].LoadBalancerArn" --output text 2>/dev/null | head -n1`; \
	  if [ -n "$$LBARN_DNS" ]; then \
	    LARN=`$(AWS) elbv2 describe-listeners --load-balancer-arn "$$LBARN_DNS" --query 'Listeners[?Port==\`443\`].ListenerArn' --output text 2>/dev/null | head -n1`; \
	  fi; \
	  if [ -z "$$LARN" ] && [ -n "$(ALB_SG_ID)" ]; then \
	    LBARN_SG=`$(AWS) elbv2 describe-load-balancers --query "LoadBalancers[?contains(SecurityGroups, \`$(ALB_SG_ID)\`)].LoadBalancerArn" --output text 2>/dev/null | head -n1`; \
	    if [ -n "$$LBARN_SG" ]; then \
	      LARN=`$(AWS) elbv2 describe-listeners --load-balancer-arn "$$LBARN_SG" --query 'Listeners[?Port==\`443\`].ListenerArn' --output text 2>/dev/null | head -n1`; \
	    fi; \
	  fi; \
	fi; \
	echo "HTTPS_LISTENER_ARN  : $$LARN"
	@echo
	@echo "----- Container -----"
	@echo "ECR_REPO_NAME       : $(ECR_REPO_NAME)"
	@echo "ECR_URI             : $(ECR_URI)"
	@echo "IMAGE_LOCAL         : $(IMAGE_LOCAL)"
	@echo "IMAGE_URI           : $(IMAGE_URI)"
	@echo "CPU_UNITS           : $(CPU_UNITS)"
	@echo "MEM_MIB             : $(MEM_MIB)"
	@echo "DESIRED_COUNT       : $(DESIRED_COUNT)"
	@echo "CONTAINER_PORT      : $(CONTAINER_PORT)"
	@echo
	@echo "----- App Params -----"
	@echo "HOSTNAME            : $(HOSTNAME)"
	@echo "AZ_SPEECH_PARAM     : $(AZ_SPEECH_PARAM)"
	@echo "AZ_SPEECH_REGION    : $(AZ_SPEECH_REGION)"

.PHONY: ensure-env
ensure-env:
	@test -f "$(SVC_DIR)/.exports.env" || { echo "❌ Missing $(SVC_DIR)/.exports.env. Run \`make exports\` first."; exit 1; }

.PHONY: n8n-outputs
n8n-outputs:
	$(call req,N8N_STACK)
	@echo "🔎 $(N8N_STACK) outputs (if any):"
	@$(AWS) cloudformation describe-stacks --stack-name "$(N8N_STACK)" 2>/dev/null \
	  | jq -r '.Stacks[0].Outputs[]? | "\(.OutputKey)=\(.OutputValue)"'

.PHONY: exports
exports:
	@REGION="$(REGION)" \
	ALB_DNS_NAME="$(ALB_DNS_NAME)" \
	ALB_SG_ID="$(ALB_SG_ID)" \
	SVC_DIR="$(SVC_DIR)" \
	ENV="$(ENV)" \
	ACCOUNT_ID="$(ACCOUNT_ID)" \
	VPC_ID="$(VPC_ID)" \
	PUBLIC_SUBNET1_ID="$(PUBLIC_SUBNET1_ID)" \
	PUBLIC_SUBNET2_ID="$(PUBLIC_SUBNET2_ID)" \
	ALB_HOSTED_ZONE_ID="$(ALB_HOSTED_ZONE_ID)" \
	HTTPS_LISTENER_ARN="$(HTTPS_LISTENER_ARN)" \
	HOSTNAME="$(HOSTNAME)" \
	ECR_URI="$(ECR_URI)" \
	IMAGE_URI="$(IMAGE_URI)" \
	CPU_UNITS="$(CPU_UNITS)" \
	MEM_MIB="$(MEM_MIB)" \
	DESIRED_COUNT="$(DESIRED_COUNT)" \
	CONTAINER_PORT="$(CONTAINER_PORT)" \
	AZ_SPEECH_PARAM="$(AZ_SPEECH_PARAM)" \
	AZ_SPEECH_REGION="$(AZ_SPEECH_REGION)" \
	bash scripts/write_exports.sh

# ===============================
# ECR / Image
# ===============================

.PHONY: ecr-create
ecr-create:
	@$(AWS) ecr describe-repositories --repository-names $(ECR_REPO_NAME) >/dev/null 2>&1 \
	  || $(AWS) ecr create-repository --repository-name $(ECR_REPO_NAME) >/dev/null
	@echo "✅ ECR repo ensured: $(ECR_URI)"

.PHONY: ecr-login
ecr-login:
	@$(AWS) ecr get-login-password 2>/dev/null | docker login --username AWS --password-stdin $(ACCOUNT_ID).dkr.ecr.$(REGION).amazonaws.com
	@echo "✅ Docker logged in to ECR"

.PHONY: build
build:
	docker build -t $(IMAGE_LOCAL) $(BUILD_CONTEXT)

.PHONY: tag
tag:
	docker tag $(IMAGE_LOCAL) $(IMAGE_URI)

.PHONY: push
push: ecr-create ecr-login tag
	docker push $(IMAGE_URI)
	@echo "✅ Pushed: $(IMAGE_URI)"

.PHONY: release
release: build push

# ===============================
# CFN Deploy (service + DNS)
# ===============================
.PHONY: deploy
deploy: ensure-env
	# Fail fast if any required value is missing from .exports.env
	: "$${ENV:?set in .exports.env}"; \
	: "$${REGION:?set in .exports.env}"; \
	: "$${IMAGE_URI:?set in .exports.env}"; \
	: "$${HOSTNAME:?set in .exports.env}"; \
	: "$${HTTPS_LISTENER_ARN:?set in .exports.env}"; \
	: "$${CPU_UNITS:?set in .exports.env}"; \
	: "$${MEM_MIB:?set in .exports.env}"; \
	: "$${DESIRED_COUNT:?set in .exports.env}"; \
	: "$${CONTAINER_PORT:?set in .exports.env}"; \
	: "$${AZ_SPEECH_PARAM:?set in .exports.env}"; \
	: "$${AZ_SPEECH_REGION:?set in .exports.env}"; \
	echo "🚀 Deploying $(SVC_STACK) using vars from $(SVC_DIR)/.exports.env"; \
	$(AWS) cloudformation deploy \
	  --stack-name "$(SVC_STACK)" \
	  --template-file "$(SVC_TEMPLATE)" \
	  --capabilities CAPABILITY_IAM \
	  --no-fail-on-empty-changeset \
	  --parameter-overrides \
	    EnvironmentName="$(ENV)" \
	    ContainerImage="$(IMAGE_URI)" \
	    Hostname="$(HOSTNAME)" \
		HttpsListenerArn="arn:aws:elasticloadbalancing:us-east-1:944604148647:listener/app/prod-n8n-alb/5192a4eae95e5a17/93ff27b1e2aa1971" \
	    CpuUnits="$(CPU_UNITS)" \
	    MemoryMiB="$(MEM_MIB)" \
	    DesiredCount="$(DESIRED_COUNT)" \
	    ContainerPort="$(CONTAINER_PORT)" \
	    AzSpeechKeyParamName="$(AZ_SPEECH_PARAM)" \
	    AzSpeechRegion="$(AZ_SPEECH_REGION)" \
		VpcExportName="prod-n8n-vpc" \
		PublicSubnet1ExportName="prod-n8n-pub-b" \
		PublicSubnet2ExportName="prod-n8n-pub-a" \AlbSgExportName="prod-n8n-alb-sq"; \
	echo "✅ Service stack deployed: $(SVC_STACK)"

.PHONY: dns-up
dns-up:
	$(call req,ALB_DNS_NAME)
	$(call req,ALB_HOSTED_ZONE_ID)
	@echo "🚀 Deploying $(DNS_STACK) using $(DNS_TEMPLATE)"
	@$(AWS) cloudformation deploy \
	  --stack-name "$(DNS_STACK)" \
	  --template-file "$(DNS_TEMPLATE)" \
	  --parameter-overrides \
	      EnvironmentName=$(ENV) \
	      RecordName=$(HOSTNAME) \
	      AlbDnsNameExportName=$(EXPORT_PREFIX)$(EXPORT_ALB_DNS_NAME_SUFFIX) \
	      AlbHostedZoneIdExportName=$(EXPORT_PREFIX)$(EXPORT_ALB_HOSTED_ZONE_ID_SUFFIX)
	@echo "✅ DNS stack deployed: $(DNS_STACK)"

# ===============================
# Ops
# ===============================

.PHONY: logs
logs:
	@LOG_GROUP="/ecs/$(ENV)-translate"; \
	echo "Tailing $${LOG_GROUP} (Ctrl+C to stop)"; \
	$(AWS) logs tail "$${LOG_GROUP}" --follow --since 10m

.PHONY: wake-hit
wake-hit:
	@echo "GET https://$(HOSTNAME)/health"
	@curl -fsSL "https://$(HOSTNAME)/health" || true
	@echo

.PHONY: dns-fix
dns-fix: dns-up
	@echo "🔁 DNS reapplied."

.PHONY: down
down:
	@echo "🛑 TEARDOWN in order: dns → service"
	-@$(AWS) cloudformation delete-stack --stack-name "$(DNS_STACK)"
	-@$(AWS) cloudformation wait stack-delete-complete --stack-name "$(DNS_STACK)"
	-@$(AWS) cloudformation delete-stack --stack-name "$(SVC_STACK)"
	-@$(AWS) cloudformation wait stack-delete-complete --stack-name "$(SVC_STACK)"
	@echo "✅ translate service + dns removed"

.PHONY: up
up: info release deploy dns-up wake-hit
	@echo "🎉 translate.sote-partners.com is rolling out"

.PHONY: discover-alb
discover-alb:  ## make discover-alb ALB_NAME=<your-alb-name>
	@ALB_NAME="prod-n8n-alb"; \
	if [ -z "$$ALB_NAME" ]; then echo "Usage: make discover-alb ALB_NAME=<alb>"; exit 1; fi; \
	j=$$($(AWS) elbv2 describe-load-balancers --names "$$ALB_NAME" --query 'LoadBalancers[0]' 2>/dev/null); \
	if [ -z "$$j" ] || [ "$$j" = "null" ]; then echo "ALB not found: $$ALB_NAME"; exit 1; fi; \
	ALB_ARN=$$(echo "$$j" | jq -r '.LoadBalancerArn'); \
	ALB_DNS_NAME=$$(echo "$$j" | jq -r '.DNSName'); \
	ALB_HOSTED_ZONE_ID=$$(echo "$$j" | jq -r '.CanonicalHostedZoneId'); \
	HTTPS_LISTENER_ARN=$$($(AWS) elbv2 describe-listeners --load-balancer-arn "$$ALB_ARN" \
	  --query 'Listeners[?Port==`443`].ListenerArn' --output text 2>/dev/null); \
	echo "ALB_ARN=$$ALB_ARN"; \
	echo "ALB_DNS_NAME=$$ALB_DNS_NAME"; \
	echo "ALB_HOSTED_ZONE_ID=$$ALB_HOSTED_ZONE_ID"; \
	echo "HTTPS_LISTENER_ARN=$$HTTPS_LISTENER_ARN"; \
	echo; \
	echo "👉 export these next time:"; \
	echo "export ALB_DNS_NAME=$$ALB_DNS_NAME"; \
	echo "export ALB_HOSTED_ZONE_ID=$$ALB_HOSTED_ZONE_ID"; \
	echo "export HTTPS_LISTENER_ARN=$$HTTPS_LISTENER_ARN"

.PHONY: write-exports
write-exports:  ## persist the current env vars to .exports.env
	@test -n "$(ALB_DNS_NAME)" || (echo "Set ALB_DNS_NAME env first"; exit 1)
	@test -n "$(ALB_HOSTED_ZONE_ID)" || (echo "Set ALB_HOSTED_ZONE_ID env first"; exit 1)
	@test -n "$(HTTPS_LISTENER_ARN)" || (echo "Set HTTPS_LISTENER_ARN env first"; exit 1)
	@echo "Appending to .exports.env"
	@{ \
	  echo "ALB_DNS_NAME=$(ALB_DNS_NAME)"; \
	  echo "ALB_HOSTED_ZONE_ID=$(ALB_HOSTED_ZONE_ID)"; \
	  echo "HTTPS_LISTENER_ARN=$(HTTPS_LISTENER_ARN)"; \
	} >> .exports.env