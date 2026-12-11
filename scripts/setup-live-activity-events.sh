#!/usr/bin/env bash
# One-time setup of the approvals Live Activity's wake-up: `bash scripts/setup-live-activity-events.sh`, after the
# merged server is deployed. Safe to run again: it creates only what is missing.
# Why: Cloud Run gives CPU only during requests, so a card nobody changes would go stale after three hours. While a
# card is up the server books one Cloud Tasks wake-up two hours ahead. Every other change is pushed inside the
# request that made it, so no Eventarc trigger is needed.
# Cost: Cloud Tasks' first million operations a month are free. No Scheduler job, no always-on CPU, no new service.
set -euo pipefail
PROJECT=nahj-a27a4
REGION=europe-west2
SERVICE=nahj
CONTAINER=app-container
QUEUE=nahj-live-heartbeat
SITE=https://nahj-os.web.app
SA_NAME=nahj-live-trigger
SA="$SA_NAME@$PROJECT.iam.gserviceaccount.com"
# Always this account, per call: the machine's active account is not changed.
ACCOUNT="${NAHJ_GCLOUD_ACCOUNT:-volcanokw@gmail.com}"
g() { gcloud "$@" --project="$PROJECT" --account="$ACCOUNT"; }

CURRENT="$(g run services describe "$SERVICE" --region="$REGION" --format=json)"
RUNTIME_SA="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["spec"]["template"]["spec"]["serviceAccountName"])' <<<"$CURRENT")"

g services enable cloudtasks.googleapis.com

# The identity the wake-up is signed with. It holds no role on the project: the server only checks who signed.
g iam service-accounts describe "$SA" >/dev/null 2>&1 || {
  g iam service-accounts create "$SA_NAME" --display-name="NAHJ Live Activity wake-up"
  sleep 20 # a new account takes a moment to be known to IAM
}

g tasks queues describe "$QUEUE" --location="$REGION" >/dev/null 2>&1 ||
  g tasks queues create "$QUEUE" --location="$REGION" --max-attempts=3 \
    --max-concurrent-dispatches=1 --max-dispatches-per-second=1

# The server may add to this queue only, and sign its tasks as the wake-up account only.
g tasks queues add-iam-policy-binding "$QUEUE" --location="$REGION" \
  --member="serviceAccount:$RUNTIME_SA" --role=roles/cloudtasks.enqueuer >/dev/null
g iam service-accounts add-iam-policy-binding "$SA" \
  --member="serviceAccount:$RUNTIME_SA" --role=roles/iam.serviceAccountUser >/dev/null

# Every host the service answers on: the token's audience must be on one of them.
HOSTS="$(python3 -c '
import json, sys
from urllib.parse import urlparse
d = json.load(sys.stdin)
urls = [d["status"]["url"], sys.argv[1]] + json.loads(d["metadata"].get("annotations", {}).get("run.googleapis.com/urls", "[]"))
print("|".join(sorted({urlparse(u).netloc for u in urls})))
' "$SITE" <<<"$CURRENT")"
WANTED=("LIVE_HEARTBEAT_QUEUE=projects/$PROJECT/locations/$REGION/queues/$QUEUE" "LIVE_HEARTBEAT_URL=$SITE/api/live/heartbeat"
  "LIVE_TRIGGER_SA=$SA" "LIVE_EVENTS_HOSTS=$HOSTS")
# An update makes a new revision, so it is skipped when the values are all there.
if ! python3 -c '
import json, sys
env = {e["name"]: e.get("value") for c in json.load(sys.stdin)["spec"]["template"]["spec"]["containers"] if c.get("name") == sys.argv[1] for e in c.get("env", [])}
sys.exit(0 if all(env.get(k) == v for k, v in (a.split("=", 1) for a in sys.argv[2:])) else 1)
' "$CONTAINER" "${WANTED[@]}" <<<"$CURRENT"; then
  # gcloud rejects global flags (--project, --account, --quiet) after --container, so they come first here.
  gcloud run services update "$SERVICE" --project="$PROJECT" --account="$ACCOUNT" --quiet \
    --region="$REGION" --container="$CONTAINER" \
    --update-env-vars="^;^$(IFS=';'; echo "${WANTED[*]}")"
fi
echo "Done. Undo with: gcloud tasks queues delete $QUEUE; gcloud iam service-accounts delete $SA; gcloud run services update $SERVICE --remove-env-vars=LIVE_HEARTBEAT_QUEUE,LIVE_HEARTBEAT_URL,LIVE_TRIGGER_SA,LIVE_EVENTS_HOSTS"
