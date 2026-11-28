#!/usr/bin/env bash
# Tier classification fixture for dependency-autopilot.yml.
#
# Run just the committed classifier from triage, not the surrounding workflow.
# The historical cases below should detect a change to the code CI deploys,
# not merely a change to a test copy of that code.
set -uo pipefail

workflow="$(dirname -- "${BASH_SOURCE[0]}")/../.github/workflows/dependency-autopilot.yml"
classifier="$(python3 - "$workflow" <<'PYTHON'
from pathlib import Path
import sys

import yaml

workflow = yaml.safe_load(Path(sys.argv[1]).read_text(encoding="utf-8"))
steps = [step for step in workflow["jobs"]["triage"]["steps"] if step.get("id") == "triage"]
if len(steps) != 1 or not isinstance(steps[0].get("run"), str):
    sys.exit("classifier fixture: expected one triage run step")

lines = steps[0]["run"].splitlines()
start = "# Keep this classifier in lockstep with tests/classify-tier.test.sh."
stop = 'if [ "$allgreen" != "1" ]; then tier="review"; reason="${reason}; not all CI green"; fi'
if lines.count(start) != 1 or lines.count(stop) != 1:
    sys.exit("classifier fixture: expected one begin and one end boundary")

fragment = lines[lines.index(start) + 1 : lines.index(stop)]
if not fragment or fragment[0] != 'tier="review"; reason="unclassified"' or fragment[-1] != "fi":
    sys.exit("classifier fixture: unexpected classifier boundaries")
print("\n".join(fragment))
PYTHON
)" || exit 1

classify() {
  printf '%s\n' 'title=$1 BRANCH=$2' "$classifier" 'printf "%-7s %s\n" "$tier" "$reason"' |
    env -i PATH=/dev/null "$BASH" --noprofile --norc -epru -s -- "$1" "$2"
}

fails=0
check() { # label expected_tier expected_reason_substr title branch
  local out
  if ! out="$(classify "$4" "$5")"; then
    printf 'FAIL - %s\n       classifier process failed\n' "$1"
    fails=$((fails+1))
    return
  fi
  local tier="${out%% *}"
  if [[ "$tier" == "$2" && "$out" == *"$3"* ]]; then
    printf 'ok   - %s\n       -> %s\n' "$1" "$out"
  else
    printf 'FAIL - %s\n       got: %s\n' "$1" "$out"; fails=$((fails+1))
  fi
}

echo "== real open pushbot security PRs (were all 'unclassified'):"
check '#1570 next 16.1->16.3 (same major)' review 'within 16.x' \
  'chore(deps): Update dependency next@>=16.1.0-canary.0 <16.1.5 to >=16.3.0 [SECURITY]' 'renovate/npm-next-vulnerability'
check '#1568 next 15.6->16.3 (major line)' review '15.x -> 16.x' \
  'chore(deps): Update dependency next@>=15.6.0-canary.0 <16.1.5 to >=16.3.0 [SECURITY]' 'renovate/npm-next-vulnerability'
check '#1567 hono 4.11->4.13' review 'within 4.x' \
  'chore(deps): Update dependency hono@<4.11.7 to >=4.13.1 [SECURITY]' 'renovate/npm-hono-vulnerability'
check '#1565 postcss 8.5->8.5' review 'within 8.x' \
  'chore(deps): Update dependency postcss@<8.5.18 to >=8.5.26 [SECURITY]' 'renovate/npm-postcss-vulnerability'
check '#1564 node-server v2 (no from-version)' review 'security advisory' \
  'chore(deps): Update dependency @hono/node-server@<1.19.13 to v2 [SECURITY]' 'renovate/npm-node-server-vulnerability'

echo
echo "== must not regress:"
check 'grouped minor/patch stays safe' safe 'grouped minor/patch' \
  'chore(deps): bump the minor-and-patch group' 'renovate/minor-and-patch'
check 'ordinary patch stays safe' safe 'single non-major' \
  'chore(deps): bump lodash from 4.17.20 to 4.17.21' 'dependabot/npm_and_yarn/lodash-4.17.21'
check 'ordinary major stays review' review 'major bump 3.x -> 4.x' \
  'chore(deps): bump express from 3.1.0 to 4.0.0' 'dependabot/npm_and_yarn/express-4.0.0'
check '0.x minor stays review' review '0.x minor' \
  'chore(deps): bump foo from 0.3.1 to 0.4.0' 'dependabot/npm_and_yarn/foo-0.4.0'
check 'GHA underscore branch stays safe' safe 'grouped minor/patch' \
  'chore(deps): bump actions/checkout from 4 to 5' 'dependabot/github_actions/actions/checkout-5'

echo
[ "$fails" -eq 0 ] && echo "ALL PASS" || { echo "$fails FAILURES"; exit 1; }
