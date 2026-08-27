#!/bin/bash
# Drives the Swift client hard against a running stack, writing real data and tripping the rate limiter; never point it at production.
set -uo pipefail
cd "$(dirname "$0")"

BASE=${VOTEFIRST_HOST:-http://localhost:18080}
PROJECT=${VOTEFIRST_PROJECT:-demo-product}
if ! curl -fsS "$BASE/health" >/dev/null 2>&1; then
  echo "Nothing is answering on $BASE. Bring the stack up first."
  exit 1
fi

# A settings row with no VotableColumns reads its suggestion flag off a key it does not carry, so the seeded demo row is repaired.
if command -v psql >/dev/null 2>&1; then
  pgs() { PGPASSWORD=votetest command psql -h localhost -p 15432 -U postgres -d voteflow_webservice -tA "$@"; }
  shape=$(pgs -c "select coalesce((public_roadmap_settings ? 'VotableColumns')::text, 'none') from projects where slug = '$PROJECT';" 2>/dev/null)
  if [ "$shape" = "false" ] || [ "$shape" = "none" ]; then
    pgs -c "update projects set public_roadmap_settings = '{
      \"ShowVotes\": true, \"ShowViews\": true, \"ShowComments\": true, \"ShowProgress\": true,
      \"AllowVoting\": true, \"AllowComments\": true, \"AllowSuggestions\": true,
      \"ShowDenied\": true, \"ShowArchived\": false,
      \"VotableColumns\": [\"suggested\", \"review\", \"progress\"],
      \"VBAllowVoting\": true, \"VBAllowComments\": true, \"VBAllowSuggestions\": true,
      \"VBShowDenied\": true,
      \"WeightedVotingEnabled\": true, \"UseWeightedDemandScore\": true
    }'::jsonb where slug = '$PROJECT';" >/dev/null
    echo "Project '$PROJECT' carried settings the application cannot read. Rewritten for this run."
  fi
fi

# The embed key is read from the database rather than written down, since reseeding mints a new one.
if [ -z "${VOTEFIRST_KEY:-}" ] && command -v psql >/dev/null 2>&1; then
  pg() { PGPASSWORD=votetest command psql -h localhost -p 15432 -U postgres -d voteflow_webservice -tA "$@"; }
  VOTEFIRST_KEY=$(pg -c "select coalesce(embed_key,'') from projects where slug = '$PROJECT';" | head -1)
  if [ -z "$VOTEFIRST_KEY" ]; then
    VOTEFIRST_KEY="vf_pk_stress_$(date +%s)"
    pg -c "update projects set embed_key = '$VOTEFIRST_KEY' where slug = '$PROJECT';" >/dev/null
    echo "Project '$PROJECT' had no embed key. Minted one for this run."
  fi
  export VOTEFIRST_KEY
fi

swift build -c release || exit 1
exec ./.build/release/Stress
