#!/usr/bin/env bash
# Compares Access Explainer with Salesforce for every active user in the org (demo users, admins and
# Salesforce's own system users) and every record from seed-standard-records.apex: Accounts, a
# Contact, an Opportunity, a Case, a Lead, Tasks and an Event, each with one field.
# Usage: scripts/demo/check-standard.sh [target-org] [--why]   (--why prints every reason too)
set -euo pipefail
org="${1:-ae-dev}"
verbose=false
[ "${2:-}" = "--why" ] && verbose=true
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
users=$(sf data query --target-org "$org" --json \
  --query "SELECT Id FROM User WHERE IsActive = true ORDER BY UserType, Name" |
  node -e "const d=JSON.parse(require('fs').readFileSync(0));for(const r of d.result.records)console.log(r.Id)")
printf '%-26s %-38s %-6s %-7s %s\n' "User" "Record" "Access" "Field" "Engine vs Salesforce"
total=0
agreed=0
for user in $users; do
  for group in Core Core2 Activity; do
    sed "s/{{USER}}/$user/; s/{{GROUP}}/$group/; s/{{VERBOSE}}/$verbose/" "$here/check-standard.apex" > "$tmp/check.apex"
    sf apex run --file "$tmp/check.apex" --target-org "$org" 2>/dev/null | tr -d '\r' |
      grep 'USER_DEBUG' | sed 's/.*|DEBUG|//' > "$tmp/out.txt" || true
    while IFS='~' read -r tag name record access field result max; do
      if [ "$tag" = ROW ]; then
        printf '%-26s %-38s %-6s %-7s %s\n' "$name" "$record" "$access" "$field" "$result"
      else
        echo "      $name"
      fi
    done < <(grep -E '^(ROW|WHY)~' "$tmp/out.txt")
    sum=$(grep '^SUM~' "$tmp/out.txt" || echo 'SUM~0~0')
    agreed=$((agreed + $(echo "$sum" | cut -d'~' -f2)))
    total=$((total + $(echo "$sum" | cut -d'~' -f3)))
  done
done
echo
echo "Agreement: $agreed of $total verdicts (record Read/Edit/Delete and one field per record)."
