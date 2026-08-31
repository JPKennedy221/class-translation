# === settings (yours) ===
REGION=us-east-1
ROOT_DOMAIN=sote-partners.com
ALB_DNS=prod-n8n-alb-1820735841.us-east-1.elb.amazonaws.com
ALB_ZONE_ID=Z35SXDOTRQ7X7K
HOSTNAME=translate.sote-partners.com

# 1) Find your hosted zone ID for sote-partners.com
ZONE_ID=$(aws route53 list-hosted-zones-by-name --dns-name "$ROOT_DOMAIN" \
  --query 'HostedZones[0].Id' --output text | sed 's|/hostedzone/||')

# 2) Create/Upsert A + AAAA alias to the ALB
cat > /tmp/translate-alias.json <<JSON
{
  "Comment": "Create/Update translate.sote-partners.com -> ALB",
  "Changes": [
    {
      "Action": "UPSERT",
      "ResourceRecordSet": {
        "Name": "$HOSTNAME",
        "Type": "A",
        "AliasTarget": {
          "HostedZoneId": "$ALB_ZONE_ID",
          "DNSName": "$ALB_DNS",
          "EvaluateTargetHealth": false
        }
      }
    },
    {
      "Action": "UPSERT",
      "ResourceRecordSet": {
        "Name": "$HOSTNAME",
        "Type": "AAAA",
        "AliasTarget": {
          "HostedZoneId": "$ALB_ZONE_ID",
          "DNSName": "$ALB_DNS",
          "EvaluateTargetHealth": false
        }
      }
    }
  ]
}
JSON

aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" \
  --change-batch file:///tmp/translate-alias.json