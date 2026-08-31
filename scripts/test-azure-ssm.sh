#!/usr/bin/env bash
set -euo pipefail

AWS_REGION="${AWS_REGION:-us-east-1}"
SSM_PARAM="${SSM_PARAM:-/translate/az_speech_key}"
AZURE_REGION="${AZURE_REGION:-${AZ_SPEECH_REGION:-eastus}}"

echo "🔎 Reading SSM parameter '$SSM_PARAM' from region '$AWS_REGION'..."
AZ_KEY_JSON="$(aws ssm get-parameter --with-decryption --name "$SSM_PARAM" --region "$AWS_REGION")"
AZ_KEY="$(echo "$AZ_KEY_JSON" | jq -r '.Parameter.Value')"
if [[ -z "$AZ_KEY" || "$AZ_KEY" == "null" ]]; then
  echo "❌ Parameter value is empty."
  exit 1
fi
echo "✅ SSM parameter retrieved."

STS_URL="https://${AZURE_REGION}.api.cognitive.microsoft.com/sts/v1.0/issueToken"
echo "🌐 Requesting Azure Speech token from: $STS_URL"

# NOTE: The -d '' (empty body) makes curl send Content-Length: 0 (avoids HTTP 411)
HTTP_BODY="$(mktemp)"
HTTP_CODE=$(curl -sS -o "$HTTP_BODY" -w "%{http_code}" \
  -X POST \
  -H "Ocp-Apim-Subscription-Key: $AZ_KEY" \
  -d '' \
  "$STS_URL" || true)

if [[ "$HTTP_CODE" != "200" ]]; then
  echo "❌ Token request failed (HTTP $HTTP_CODE). Response:"
  cat "$HTTP_BODY"
  rm -f "$HTTP_BODY"
  exit 2
fi

TOKEN="$(cat "$HTTP_BODY")"
rm -f "$HTTP_BODY"

if [[ -z "$TOKEN" ]]; then
  echo "❌ Received empty token."
  exit 2
fi
echo "✅ Token issued. (length: ${#TOKEN})"

VOICES_URL="https://${AZURE_REGION}.tts.speech.microsoft.com/cognitiveservices/voices/list"
echo "🗣  Checking Voices list endpoint with Bearer token..."
HTTP_CODE=$(curl -sS -o /dev/null -w "%{http_code}" \
  -H "Authorization: Bearer $TOKEN" "$VOICES_URL" || true)

if [[ "$HTTP_CODE" == "200" ]]; then
  echo "🎉 Secret and region look GOOD. Voices endpoint returned 200."
else
  echo "⚠️  Token worked but voices endpoint returned HTTP $HTTP_CODE (this can still be fine)."
fi