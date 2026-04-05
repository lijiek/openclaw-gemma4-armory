#!/usr/bin/env bash
set -euo pipefail

STATE_DIR="${OPENCLAW_STATE_DIR:-$HOME/.openclaw}"
ENV_FILE="${STATE_DIR}/.env"
MODEL_ID="google-ai/gemma-4-31b-it"
GOOGLE_MODEL_ID="models/gemma-4-31b-it"
BASE_URL="https://generativelanguage.googleapis.com/v1beta"

if [[ -f "$ENV_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$ENV_FILE"
fi

if [[ -z "${OPENCLAW_GOOGLE_AI_API_KEY:-}" ]]; then
  echo "OPENCLAW_GOOGLE_AI_API_KEY is not set."
  echo "Put it in ${ENV_FILE} or export it before running this script."
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "jq is required."
  exit 1
fi

echo "== Gateway status =="
openclaw gateway status | sed -n '1,40p'
echo

echo "== Model list =="
openclaw models list | grep -i 'gemma\|google-ai' || true
echo

echo "== Auth probe =="
openclaw models status --probe | sed -n '1,220p'
echo

echo "== Google models API =="
curl -sS \
  -H "x-goog-api-key: ${OPENCLAW_GOOGLE_AI_API_KEY}" \
  "${BASE_URL}/models" \
  | jq -r '.models[]?.name' \
  | grep "^${GOOGLE_MODEL_ID}$"
echo

echo "== Simple generation =="
curl -sS \
  -H "x-goog-api-key: ${OPENCLAW_GOOGLE_AI_API_KEY}" \
  -H "Content-Type: application/json" \
  -X POST \
  "${BASE_URL}/models/gemma-4-31b-it:generateContent" \
  -d '{"contents":[{"parts":[{"text":"Reply with OK only."}]}]}' \
  | jq -r '.candidates[0].content.parts[0].text // .error.message'
echo

echo "== Function calling =="
curl -sS \
  -H "x-goog-api-key: ${OPENCLAW_GOOGLE_AI_API_KEY}" \
  -H "Content-Type: application/json" \
  -X POST \
  "${BASE_URL}/models/gemma-4-31b-it:generateContent" \
  -d '{
    "contents":[
      {
        "role":"user",
        "parts":[
          {
            "text":"Use the add_numbers tool with a=2 and b=3. Do not answer in natural language."
          }
        ]
      }
    ],
    "tools":[
      {
        "functionDeclarations":[
          {
            "name":"add_numbers",
            "description":"Add two numbers.",
            "parameters":{
              "type":"object",
              "properties":{
                "a":{"type":"number"},
                "b":{"type":"number"}
              },
              "required":["a","b"]
            }
          }
        ]
      }
    ],
    "toolConfig":{
      "functionCallingConfig":{"mode":"AUTO"}
    }
  }' \
  | jq '.candidates[0].content.parts'
