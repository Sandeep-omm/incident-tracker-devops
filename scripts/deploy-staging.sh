#!/bin/sh
set -eu

image="$1"

minikube image load "$image"
minikube kubectl -- -n staging set image deployment/incident-api "api=$image"
minikube kubectl -- -n staging rollout status deployment/incident-api --timeout=120s

forward_log=$(mktemp)
minikube kubectl -- -n staging port-forward \
    --address 127.0.0.1 service/incident-api :8080 >"$forward_log" 2>&1 &
forward_pid=$!
trap 'kill "$forward_pid" 2>/dev/null || true; rm -f "$forward_log"' EXIT

port=""
for attempt in $(seq 1 15); do
    port=$(sed -n 's/^Forwarding from 127\.0\.0\.1:\([0-9]*\) -> .*/\1/p' "$forward_log" | head -n 1)
    [ -n "$port" ] && break
    sleep 1
done

if [ -z "$port" ]; then
    cat "$forward_log"
    exit 1
fi

curl -fsS --max-time 10 "http://127.0.0.1:$port/incidents"
printf '\n'
curl -fsS --max-time 10 "http://127.0.0.1:$port/actuator/health"
printf '\nStaging smoke checks passed for %s\n' "$image"
