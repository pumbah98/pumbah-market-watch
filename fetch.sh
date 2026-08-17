#!/usr/bin/env bash
set -euo pipefail

symbol=${1:?missing symbol}
template=${2:?missing endpoint template}
source_name=${3:-none}
inline_key=${4:-}
key_file=${5:-}
key_env=${6:-}

key=""
case "$source_name" in
  inline) key="$inline_key" ;;
  file) [[ -n "$key_file" && -r "$key_file" ]] && key=$(<"$key_file") ;;
  env) [[ -n "$key_env" ]] && key=$(printenv "$key_env" 2>/dev/null || true) ;;
esac

interval=${7:-15m}
history_range=${8:-1d}

url=${template//\{symbol\}/$symbol}
url=${url//\{interval\}/$interval}
url=${url//\{range\}/$history_range}
url=${url//\{key\}/$key}

response=$(curl -fsS --compressed --max-time 10 -A "Mozilla/5.0" "$url" 2>/dev/null || true)

# Yahoo sometimes exposes XAUUSD=X as a quote but omits intraday candles.
# Use the gold futures feed as a transparent data fallback for the chart.
if [[ "$symbol" == "XAUUSD=X" ]] && ! printf '%s' "$response" | jq -e '.chart.result[0].timestamp | length > 0' >/dev/null 2>&1; then
  fallback_url=${template//\{symbol\}/GC=F}
  fallback_url=${fallback_url//\{interval\}/$interval}
  fallback_url=${fallback_url//\{range\}/$history_range}
  fallback_url=${fallback_url//\{key\}/$key}
  response=$(curl -fsS --compressed --max-time 10 -A "Mozilla/5.0" "$fallback_url")
fi

if [[ -z "$response" ]]; then
  exit 1
fi
printf '%s' "$response"
