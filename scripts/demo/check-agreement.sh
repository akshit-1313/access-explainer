#!/usr/bin/env bash
# Compares Access Explainer with Salesforce for every demo user and demo record, and prints a
# table: R/E/D = can read/edit/delete (Salesforce's verdict), Budget = field-level security,
# and whether the engine's reasons agree. Usage: scripts/demo/check-agreement.sh [target-org]
set -euo pipefail
org="${1:-ae-dev}"
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
printf '%-12s %-40s %-6s %-7s %s\n' "User" "Record" "Access" "Budget" "Engine vs Salesforce"
total=0
agreed=0
for user in Maya Arjun Priya Rahul ADMIN; do
for kind in Project Milestone Expense Task; do
  page=0
  more=true
  while [ "$more" = "true" ]; do
    sed "s/{{FIRST_NAME}}/$user/; s/{{KIND}}/$kind/; s/{{PAGE}}/$page/" "$here/check-agreement.apex" > "$tmp/check.apex"
    sf apex run --file "$tmp/check.apex" --target-org "$org" 2>/dev/null | grep 'USER_DEBUG' | sed 's/.*|DEBUG|//' > "$tmp/out.txt"
    while IFS='~' read -r tag name project access budget result; do
      printf '%-12s %-40s %-6s %-7s %s\n' "$name" "$project" "$access" "$budget" "$result"
    done < <(grep '^ROW~' "$tmp/out.txt")
    if ! grep -q '^SUM~' "$tmp/out.txt"; then
      echo "No result for $user / $kind / page $page: the run failed (try: sf apex run --file $tmp/check.apex)." >&2
      exit 1
    fi
    read -r a c more < <(grep '^SUM~' "$tmp/out.txt" | awk -F'~' '{print $3, $4, $5}')
    agreed=$((agreed + a))
    total=$((total + c))
    page=$((page + 1))
  done
done
done
echo
echo "Agreement: $agreed of $total verdicts (record Read/Edit/Delete, and the Budget field on projects)."
