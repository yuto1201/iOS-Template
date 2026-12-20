#!/usr/bin/env bash
# repository-test-execution: exclusive
set -euo pipefail

source "${BASH_SOURCE[0]%${BASH_SOURCE[0]##*/}}lib/prerequisites.sh"
require_test_commands "$0" git jq ruby swift codex "${CC:-cc}"

repo_root=$(cd "$(dirname "$0")/../.." && pwd -P)

if [[ "${IOS_TEMPLATE_REVIEW_FIXTURE_READY:-0}" != 1 ]]; then
  fixture_workspace=$(mktemp -d "${TMPDIR:-/tmp}/ios-template-cross-model-fixture.XXXXXX")
  fixture_workspace=$(cd "$fixture_workspace" && pwd -P)
  fixture_primary="$fixture_workspace/primary"
  fixture_linked="$fixture_primary/.worktrees/reviewer"
  fixture_archive="$fixture_workspace/tracked-files.tar"
  trap 'rm -rf "$fixture_workspace"' EXIT

  mkdir -p "$fixture_primary"
  (cd "$repo_root" && git ls-files -z | tar --null -T - -cf "$fixture_archive")
  (cd "$fixture_primary" && tar -xf "$fixture_archive")
  rm -f "$fixture_archive"
  git -C "$fixture_primary" init -q
  git -C "$fixture_primary" config user.name 'Review Fixture'
  git -C "$fixture_primary" config user.email 'review-fixture@example.invalid'
  git -C "$fixture_primary" add .
  git -C "$fixture_primary" commit -qm 'fixture base'
  git -C "$fixture_primary" commit --allow-empty -qm 'fixture head'
  mkdir -p "$fixture_primary/.worktrees" "$fixture_primary/.artifacts"
  git -C "$fixture_primary" worktree add -q --detach "$fixture_linked" HEAD
  ln -s ../../.artifacts "$fixture_linked/.artifacts"

  (cd "$fixture_linked" && IOS_TEMPLATE_REVIEW_FIXTURE_READY=1 bash tools/tests/test-cross-model-review.sh)
  exit 0
fi

workspace=$(mktemp -d "${TMPDIR:-/tmp}/ios-template-cross-model-review.XXXXXX")
issue=424243
head_sha=$(git -C "$repo_root" rev-parse HEAD)
base_sha=$(git -C "$repo_root" rev-parse HEAD~1)
artifact_issue="$repo_root/.artifacts/issues/$issue"
artifact_root="$artifact_issue/$head_sha"
artifact_sibling_lexical="$repo_root/.artifacts/issues/${issue}9"
cleanup_review_fixture() {
  local pid_file pid
  for pid_file in "$workspace"/*.pid; do
    [[ -f "$pid_file" ]] || continue
    pid=$(cat "$pid_file" 2>/dev/null || true)
    [[ "$pid" =~ ^[1-9][0-9]*$ ]] || continue
    kill -TERM "$pid" 2>/dev/null || true
    kill -KILL "$pid" 2>/dev/null || true
  done
  rm -rf "$workspace" "$artifact_issue" "$artifact_sibling_lexical"
}
trap cleanup_review_fixture EXIT
[[ ! -e "$artifact_issue" ]] || { echo "refusing to overwrite $artifact_issue" >&2; exit 1; }

fake_bin="$workspace/bin"
mkdir -p "$fake_bin" "$artifact_root"
real_codex=$(command -v codex)
[[ "$real_codex" == /* && $(/usr/bin/file -b "$real_codex") == Mach-O* ]] || { echo 'installed Codex must be a native Mach-O executable for sandbox probes' >&2; exit 1; }
  cp "$repo_root/tools/tests/fixtures/cross-model-review/claude" "$fake_bin/claude"
  cp "$repo_root/tools/tests/fixtures/cross-model-review/cursor-agent" "$fake_bin/cursor-agent"
cp "$repo_root/tools/tests/fixtures/cross-model-review/codex" "$fake_bin/codex-fixture"
"${CC:-cc}" -Wall -Werror "$repo_root/tools/tests/fixtures/cross-model-review/codex-native.c" -o "$fake_bin/codex"
cp "$repo_root/tools/tests/fixtures/gh" "$fake_bin/gh"
  chmod +x "$fake_bin/claude" "$fake_bin/cursor-agent" "$fake_bin/codex" "$fake_bin/codex-fixture" "$fake_bin/gh"
export PATH="$fake_bin:$PATH"
export FAKE_REVIEWER_LOG="$workspace/reviewer.log"
export FAKE_REVIEWER_REQUIRE_CLOSED_STDIN=1
export FAKE_GH_LOG="$workspace/gh.log"
export FAKE_GH_LABELS_FILE="$workspace/labels.json"
export FAKE_GH_COMMENTS_FILE="$workspace/comments.json"
export FAKE_GH_TYPE_LABEL=type:feature
export FAKE_GH_ISSUE_BODY="$workspace/issue-body.md"
printf '["state:review-requested"]' > "$FAKE_GH_LABELS_FILE"
printf '[]' > "$FAKE_GH_COMMENTS_FILE"
fake_codex_home="$workspace/fake-codex-home"
mkdir -p "$fake_codex_home"
fake_codex_home=$(cd "$fake_codex_home" && pwd -P)
printf 'must-not-be-readable-by-reviewer\n' > "$fake_codex_home/sentinel"
export CODEX_HOME="$fake_codex_home"

digest() { shasum -a 256 "$1" | awk '{print "sha256:" $1}'; }
assert_json() { ruby -rjson -e "$2" "$1"; }
assert_fails() {
  local message=$1
  shift
  if "$@" >"$workspace/output" 2>&1; then
    echo "expected failure: $message" >&2
    exit 1
  fi
}

cat > "$FAKE_GH_ISSUE_BODY" <<'EOF'
## Goal

Review automation

## In scope

- Opposite-model review workflow.

## Out of scope

- Application behavior.

## Acceptance criteria

- AC-1: A result is tied to the reviewed Head

## Spec anchors

- [Acceptance](specs/acceptance.md#1)

## Dependencies

- None.

## UI verification

- Not applicable.

## Delivery stage

- Stage: harden
- Time budget: 60 minutes
- Reason: Exercise one narrow review automation concern.

## Delivery profile

- Profile: strict
- Reason: Exercise the formal opposite-model review path.

## External operations

- Operation: github.read_issue
- Service: GitHub
- Environment: production
- Executor: Codex
- Approval required: no

- Operation: github.update_issue
- Service: GitHub
- Environment: production
- Executor: Codex
- Approval required: no

## User approvals

- No additional approval.
EOF
ruby "$repo_root/tools/lib/issue-contract.rb" --body "$FAKE_GH_ISSUE_BODY" --type feature --format contract \
  --issue "$issue" --repo yuto1201/iOS-Template --fetched-at 2026-08-24T00:00:00Z \
  > "$artifact_issue/issue-contract.json"
cp "$artifact_issue/issue-contract.json" "$workspace/default-contract.json"
cp "$FAKE_GH_ISSUE_BODY" "$workspace/default-issue-body.md"
contract_digest=$(digest "$artifact_issue/issue-contract.json")
printf 'diff\n' > "$artifact_root/review.diff"
printf 'image\n' > "$artifact_root/iphone-en.png"
cat > "$artifact_root/verify.json" <<JSON
{"schemaVersion":1,"issue":$issue,"baseSha":"$base_sha","headSha":"$head_sha","issueContract":{"path":".artifacts/issues/$issue/issue-contract.json","digest":"$contract_digest"}}
JSON
cat > "$artifact_root/review-packet.json" <<JSON
{"schemaVersion":1,"issue":$issue,"primaryModel":"codex","reviewerModel":"claude","baseSha":"$base_sha","headSha":"$head_sha","verifySha":"$head_sha","issueContract":{"path":".artifacts/issues/$issue/issue-contract.json","digest":"$contract_digest"},"specAnchors":["specs/acceptance.md#1"],"acceptanceCriteria":[{"id":"AC-1","text":"A result is tied to the reviewed Head"}],"diffFile":".artifacts/issues/$issue/$head_sha/review.diff","verifyFile":".artifacts/issues/$issue/$head_sha/verify.json","imageFiles":["iphone-en.png"]}
JSON

git_dir=$(git -C "$repo_root" rev-parse --path-format=absolute --absolute-git-dir)
git_common=$(git -C "$repo_root" rev-parse --path-format=absolute --git-common-dir)
artifact_issue_physical=$(cd "$artifact_issue" && pwd -P)
artifacts_physical=$(cd "$repo_root/.artifacts" && pwd -P)
artifact_sibling_physical="$artifacts_physical/issues/${issue}9"
artifact_head_physical="$artifact_issue_physical/$head_sha"
artifact_contract_physical="$artifact_issue_physical/issue-contract.json"
artifact_stale_head_physical="$artifact_issue_physical/$(printf 'f%.0s' {1..40})"
sandbox_filesystem="permissions.reviewer.filesystem={\":root\"=\"deny\",\":minimal\"=\"read\",\"$repo_root\"=\"read\",\"$git_dir\"=\"read\",\"$git_common\"=\"read\",\"$artifact_contract_physical\"=\"read\",\"$artifact_head_physical\"=\"read\"}"
reviewer_sandbox() {
  "$sandbox_codex" sandbox -c 'default_permissions="reviewer"' -c 'permissions.reviewer.extends=":read-only"' -c "$sandbox_filesystem" -c 'permissions.reviewer.network={enabled=false}' -P reviewer -- "$@"
}
probe_reviewer_sandbox() {
  sandbox_codex=$1
  reviewer_sandbox /bin/cat "$artifact_issue_physical/$head_sha/review-packet.json" >/dev/null
  reviewer_sandbox /bin/cat "$artifact_contract_physical" >/dev/null
  reviewer_sandbox /bin/cat "$artifact_head_physical/review.diff" >/dev/null
  reviewer_sandbox /bin/cat "$artifact_head_physical/verify.json" >/dev/null
  reviewer_sandbox /bin/cat "$repo_root/.artifacts/issues/$issue/$head_sha/review-packet.json" >/dev/null
  reviewer_sandbox /bin/cat "$repo_root/.artifacts/issues/$issue/issue-contract.json" >/dev/null
  reviewer_sandbox /bin/cat "$repo_root/docs/README.md" >/dev/null
  mkdir -p "$artifact_sibling_physical"
  printf 'must-not-be-readable-by-reviewer\n' > "$artifact_sibling_physical/sentinel"
  mkdir -p "$artifact_stale_head_physical"
  printf 'must-not-be-readable-by-reviewer\n' > "$artifact_stale_head_physical/sentinel"
  assert_fails 'custom reviewer profile denies sibling Issue physical artifacts' reviewer_sandbox /bin/cat "$artifact_sibling_physical/sentinel"
  assert_fails 'custom reviewer profile denies sibling Issue artifacts through the linked lexical path' reviewer_sandbox /bin/cat "$artifact_sibling_lexical/sentinel"
  assert_fails 'custom reviewer profile denies stale Head artifacts' reviewer_sandbox /bin/cat "$artifact_stale_head_physical/sentinel"
  artifact_stale_head_lexical="$repo_root/.artifacts/issues/$issue/$(basename "$artifact_stale_head_physical")"
  artifact_state_lexical="$repo_root/.artifacts/issues/$issue/state.json"
  [[ ! -e "$artifact_issue_physical/state.json" ]] || { echo 'state.json sentinel would overwrite the fixture state' >&2; exit 1; }
  printf 'must-not-be-readable-by-reviewer\n' > "$artifact_issue_physical/state.json"
  # cat also fails on a missing file, so prove that the linked paths reach the sentinels first.
  [[ -s "$artifact_stale_head_lexical/sentinel" && -s "$artifact_state_lexical" ]] || { echo 'linked reviewer sentinels are missing' >&2; exit 1; }
  assert_fails 'custom reviewer profile denies stale Head artifacts through the linked lexical path' reviewer_sandbox /bin/cat "$artifact_stale_head_lexical/sentinel"
  assert_fails 'custom reviewer profile denies the same-Issue state file' reviewer_sandbox /bin/cat "$artifact_issue_physical/state.json"
  assert_fails 'custom reviewer profile denies the same-Issue state file through the linked lexical path' reviewer_sandbox /bin/cat "$artifact_state_lexical"
  rm -f "$artifact_issue_physical/state.json"
  assert_fails 'custom reviewer profile denies the retained CODEX_HOME sentinel' reviewer_sandbox /bin/cat "$fake_codex_home/sentinel"
  assert_fails 'custom reviewer profile denies absolute executable socket creation' reviewer_sandbox /usr/bin/ruby -rsocket -e 'Socket.new(Socket::AF_INET, Socket::SOCK_STREAM, 0); exit 0'
  echo "PASS: reviewer sandbox probes on codex-cli $2"
}
codex_cli_version() {
  local reported
  reported=$("$1" --version) || return 1
  [[ "$reported" =~ ^codex-cli\ ([0-9]+\.[0-9]+\.[0-9]+[-.0-9A-Za-z]*)$ ]] || return 1
  printf '%s\n' "${BASH_REMATCH[1]}"
}
# #572: the nested evidence reads broke in codex-cli 0.179.0 and worked in 0.178.0, so an older CLI on PATH cannot
# prove the fix. Each probed version is printed on its own fixed line, and the canonical record seals this output as
# outputDigest (sha256 of stdout, a NUL byte, stderr), so the versions a run covered can be recomputed from it.
# Recorded on 2026-12-20: 0.179.0 (on PATH) and 0.178.0 (standalone release beside it) both pass every probe;
# see https://github.com/yuto1201/iOS-Template/issues/572#issuecomment-7888492225
path_codex_version=$(codex_cli_version "$real_codex") || { echo 'Codex CLI version cannot be read' >&2; exit 1; }
[[ $(printf '%s\n' 0.179.0 "$path_codex_version" | sort -V | head -n 1) == 0.179.0 ]] || { echo "sandbox probes need codex-cli 0.179.0 or later on PATH, found $path_codex_version" >&2; exit 1; }
probe_reviewer_sandbox "$real_codex" "$path_codex_version"
previous_codex=''
physical_codex=$(ruby -e 'print File.realpath(ARGV.fetch(0))' "$real_codex")
if [[ "$physical_codex" == */releases/*/bin/codex ]]; then
  for candidate in "${physical_codex%/releases/*}"/releases/0.178.0-*/bin/codex; do
    [[ -f "$candidate" && -x "$candidate" ]] && previous_codex=$candidate
  done
fi
if [[ -n "$previous_codex" ]]; then
  [[ $(codex_cli_version "$previous_codex") == 0.178.0 ]] || { echo 'the 0.178.0 release reports another version' >&2; exit 1; }
  probe_reviewer_sandbox "$previous_codex" 0.178.0
else
  echo 'UNVERIFIED: codex-cli 0.178.0 is not installed, so the sandbox probes did not run on it'
fi

review_anchor='specs/acceptance.md#1'
write_packet() {
  local primary=$1 reviewer=$2
  PRIMARY="$primary" REVIEWER="$reviewer" PACKET="$artifact_root/review-packet.json" CONTRACT="$artifact_issue/issue-contract.json" ISSUE="$issue" BASE="$base_sha" HEAD="$head_sha" DIGEST="$contract_digest" ruby -rjson -e '
    contract = JSON.parse(File.binread(ENV.fetch("CONTRACT")))
    File.write(ENV.fetch("PACKET"), JSON.generate({"schemaVersion" => 1, "issue" => ENV.fetch("ISSUE").to_i, "primaryModel" => ENV.fetch("PRIMARY"), "reviewerModel" => ENV.fetch("REVIEWER"), "baseSha" => ENV.fetch("BASE"), "headSha" => ENV.fetch("HEAD"), "verifySha" => ENV.fetch("HEAD"), "issueContract" => {"path" => ".artifacts/issues/#{ENV.fetch("ISSUE")}/issue-contract.json", "digest" => ENV.fetch("DIGEST")}, "specAnchors" => contract.fetch("specAnchors"), "acceptanceCriteria" => contract.fetch("acceptanceCriteria"), "diffFile" => ".artifacts/issues/#{ENV.fetch("ISSUE")}/#{ENV.fetch("HEAD")}/review.diff", "verifyFile" => ".artifacts/issues/#{ENV.fetch("ISSUE")}/#{ENV.fetch("HEAD")}/verify.json", "imageFiles" => ["iphone-en.png"]}))
  '
}

refresh_contract_binding() {
  contract_digest=$(digest "$artifact_issue/issue-contract.json")
  DIGEST="$contract_digest" VERIFY="$artifact_root/verify.json" ruby -rjson -e 'path = ENV.fetch("VERIFY"); value = JSON.parse(File.read(path)); value.fetch("issueContract")["digest"] = ENV.fetch("DIGEST"); File.write(path, JSON.generate(value))'
  if [[ -f "$artifact_issue/state.json" ]]; then
    DIGEST="$contract_digest" STATE="$artifact_issue/state.json" ruby -rjson -e 'path = ENV.fetch("STATE"); value = JSON.parse(File.binread(path)); value.fetch("issueContract")["digest"] = ENV.fetch("DIGEST"); File.binwrite(path, JSON.generate(value))'
  fi
}

set_anchor() {
  review_anchor=$1
  [[ "$review_anchor" == specs/* ]] || review_anchor="specs/acceptance.md#$review_anchor"
  ANCHOR="$review_anchor" BODY="$FAKE_GH_ISSUE_BODY" ruby -e 'path=ENV.fetch("BODY"); text=File.binread(path); text.sub!(/\]\(specs\/acceptance\.md#[^)]+\)/,"](#{ENV.fetch("ANCHOR")})") or abort; File.binwrite(path,text)'
  ruby "$repo_root/tools/lib/issue-contract.rb" --body "$FAKE_GH_ISSUE_BODY" --type feature --format contract \
    --issue "$issue" --repo yuto1201/iOS-Template --fetched-at 2026-08-24T00:00:00Z \
    > "$artifact_issue/issue-contract.json"
  refresh_contract_binding
}

enable_grok_route() {
  BODY="$FAKE_GH_ISSUE_BODY" ruby -e 'path=ENV.fetch("BODY"); text=File.binread(path); anchor="\n## Spec anchors\n"; addition="\n- AC-2: Opposite-review route: grok-fallback; Primary: codex; Reviewer: cursor-grok-4.6-xhigh; Approval: user-explicit; Reason: Claude is unavailable and the user approved this exact Issue.\n"; text.sub!(anchor,addition+anchor) or abort; File.binwrite(path,text)'
  ruby "$repo_root/tools/lib/issue-contract.rb" --body "$FAKE_GH_ISSUE_BODY" --type feature --format contract \
    --issue "$issue" --repo yuto1201/iOS-Template --fetched-at 2026-08-24T00:00:00Z \
    > "$artifact_issue/issue-contract.json"
  refresh_contract_binding
}

restore_default_contract() {
  cp "$workspace/default-contract.json" "$artifact_issue/issue-contract.json"
  cp "$workspace/default-issue-body.md" "$FAKE_GH_ISSUE_BODY"
  review_anchor='specs/acceptance.md#1'
  refresh_contract_binding
}

write_result() {
  local verdict=$1 reviewer=${2:-claude} result="$workspace/result.json"
  RESULT="$result" VERDICT="$verdict" REVIEWER="$reviewer" ISSUE="$issue" BASE="$base_sha" HEAD="$head_sha" DIGEST="$contract_digest" ruby -rjson -e '
    assessment = {"id" => "AC-1", "status" => (ENV.fetch("VERDICT") == "approved" ? "supported" : "unsupported"), "evidence" => ["verify.json#acceptanceEvidence/0"]}
    findings = ENV.fetch("VERDICT") == "approved" ? [] : [{"severity" => "high", "category" => "correctness", "file" => "docs/README.md", "line" => 1, "title" => "Fix required", "evidence" => "fixture", "requiredChange" => "fix it"}]
    File.write(ENV.fetch("RESULT"), JSON.generate({"schemaVersion" => 1, "issue" => ENV.fetch("ISSUE").to_i, "reviewerModel" => ENV.fetch("REVIEWER"), "baseSha" => ENV.fetch("BASE"), "headSha" => ENV.fetch("HEAD"), "verifySha" => ENV.fetch("HEAD"), "issueContractDigest" => ENV.fetch("DIGEST"), "verdict" => ENV.fetch("VERDICT"), "findings" => findings, "acceptanceAssessment" => [assessment], "reviewedAt" => "2026-08-24T00:01:00Z"}))
  '
  export FAKE_REVIEWER_RESULT="$result"
}

run_review() {
  local primary=${1:-codex}
  "$repo_root/tools/cross-model-review.sh" --primary "$primary" --packet ".artifacts/issues/$issue/$head_sha/review-packet.json" --output ".artifacts/issues/$issue/$head_sha/review.json" >/dev/null
}

clear_published_review() {
  rm -f "$artifact_root/review.json" "$artifact_root/review-receipt.json"
}

reset_review_requested() {
  clear_published_review
  rm -f "$artifact_issue/state-transition.pending.json"
  ISSUE="$issue" BASE="$base_sha" HEAD="$head_sha" DIGEST="$contract_digest" STATE="$artifact_issue/state.json" ruby -rjson -e '
    value = {
      "schemaVersion" => 1, "issue" => ENV.fetch("ISSUE").to_i,
      "repository" => "yuto1201/iOS-Template",
      "branch" => "codex/#{ENV.fetch("ISSUE")}-review-fixture",
      "worktree" => ".worktrees/#{ENV.fetch("ISSUE")}-review-fixture",
      "baseSha" => ENV.fetch("BASE"), "headSha" => ENV.fetch("HEAD"),
      "primaryImplementer" => "codex",
      "issueContract" => {"path" => ".artifacts/issues/#{ENV.fetch("ISSUE")}/issue-contract.json", "digest" => ENV.fetch("DIGEST")},
      "state" => "review-requested", "previousState" => "verify-passed",
      "resumeState" => nil, "executor" => "codex"
    }
    File.binwrite(ENV.fetch("STATE"), JSON.generate(value))
  '
  printf '["state:review-requested"]' > "$FAKE_GH_LABELS_FILE"
  printf '[]' > "$FAKE_GH_COMMENTS_FILE"
}

# The Claude-primary reviewer runs the fixed model and reasoning effort, whatever the Mac's Codex default is.
grep -Fq -- "--strict-config -m gpt-6.1-sol -c 'model_reasoning_effort=\"xhigh\"' -c 'default_permissions=\"reviewer\"'" "$repo_root/tools/request-codex-review.sh" ||
  { echo 'Codex reviewer launcher must pin gpt-6.1-sol with xhigh reasoning effort' >&2; exit 1; }
# D-080: the Codex reviewer gets up to 20 minutes; the Claude and Grok reviewers keep 10 minutes.
grep -Fq 'ENV.fetch("IOS_TEMPLATE_REVIEW_TIMEOUT_SECONDS", "1200")' "$repo_root/tools/request-codex-review.sh" &&
  grep -Fq '(1..1200).cover?(timeout_seconds)' "$repo_root/tools/request-codex-review.sh" || {
  echo 'Codex reviewer launcher must default to and cap at 1200 seconds' >&2; exit 1; }
grep -Fq 'ENV.fetch("IOS_TEMPLATE_REVIEW_TIMEOUT_SECONDS", "600")' "$repo_root/tools/cross-model-review.sh" &&
  grep -Fq '(1..600).cover?(timeout_seconds)' "$repo_root/tools/cross-model-review.sh" &&
  grep -Fq 'ENV.fetch("IOS_TEMPLATE_REVIEW_TIMEOUT_SECONDS", "600")' "$repo_root/tools/request-grok-review.sh" || {
  echo 'Claude and Grok reviewers must keep the 600-second limit' >&2; exit 1; }

script_launcher_bin="$workspace/script-launcher"
mkdir "$script_launcher_bin"
cp "$repo_root/tools/tests/fixtures/cross-model-review/codex" "$script_launcher_bin/codex"
chmod +x "$script_launcher_bin/codex"
write_packet claude codex
CODEX_HOME="$repo_root" assert_fails 'CODEX_HOME overlapping the allowed worktree fails closed' "$repo_root/tools/request-codex-review.sh" --packet ".artifacts/issues/$issue/$head_sha/review-packet.json" --output ".artifacts/issues/$issue/$head_sha/review.json"
[[ $(cat "$workspace/output") == *'blocked:environment:'* ]] || { echo 'overlapping CODEX_HOME did not fail as blocked:environment' >&2; exit 1; }
PATH="$script_launcher_bin:$fake_bin:$PATH" assert_fails 'script Codex launchers fail closed before review' "$repo_root/tools/request-codex-review.sh" --packet ".artifacts/issues/$issue/$head_sha/review-packet.json" --output ".artifacts/issues/$issue/$head_sha/review.json"
[[ $(cat "$workspace/output") == *'blocked:environment:'* ]] || { echo 'script Codex launcher did not fail as blocked:environment' >&2; exit 1; }
write_packet codex claude

# Exercise the actual Codex prompt and result publication for both packet
# versions and both evidence sources. All inputs below are isolated fixtures.
cp "$artifact_root/verify.json" "$workspace/scaffold-verify.before"
cp "$artifact_root/review.diff" "$workspace/scaffold-diff.before"
BODY="$FAKE_GH_ISSUE_BODY" ruby -e '
  path = ENV.fetch("BODY"); body = File.binread(path)
  body.sub!("\n## Spec anchors\n", "\n- AC-2: Every criterion has its own evidence reference\n- AC-3: Source paths remain finding locations only\n\n## Spec anchors\n") or abort
  File.binwrite(path, body)
'
ruby "$repo_root/tools/lib/issue-contract.rb" --body "$FAKE_GH_ISSUE_BODY" --type feature --format contract \
  --issue "$issue" --repo yuto1201/iOS-Template --fetched-at 2026-08-24T00:00:00Z \
  > "$artifact_issue/issue-contract.json"
refresh_contract_binding
for scaffold_case in v1-verify v2-verify v2-repository; do
  write_packet claude codex
  ruby -I "$repo_root/tools/lib" -rjson -rdigest -rreview-contract - "$artifact_root" "$repo_root" "$scaffold_case" <<'RUBY'
root, repo, variant = ARGV
packet_path = File.join(root, "review-packet.json")
packet = JSON.parse(File.binread(packet_path))
criteria = packet.fetch("acceptanceCriteria")
verify_path = File.join(root, "verify.json")
verify = JSON.parse(File.binread(verify_path))
verify["acceptanceEvidence"] = criteria.map { |entry| {"id" => entry.fetch("id"), "status" => "passed", "evidence" => ["review.diff"]} }
verify["visualEvaluation"] = {"status" => "not-applicable"}
verify["completedAt"] = "2026-08-24T00:00:30Z"
File.binwrite(verify_path, JSON.generate(verify))
if variant.start_with?("v2-")
  packet["schemaVersion"] = 2
  diff = IOSTemplate::ReviewContract.actual_diff(repo: repo, base_sha: packet.fetch("baseSha"), head_sha: packet.fetch("headSha"))
  File.binwrite(File.join(root, "review.diff"), diff)
  %w[diff verify].each do |key|
    path = packet.delete("#{key}File")
    packet[key] = {"path" => path, "digest" => "sha256:#{Digest::SHA256.file(File.join(root, File.basename(path))).hexdigest}"}
  end
  packet["imageFiles"] = []
end
if variant == "v2-repository"
  test_path = "tools/tests/test-review-route.sh"
  started = "2026-08-24T00:00:00Z"
  completed = "2026-08-24T00:00:20Z"
  record = packet.select { |key, _| %w[issue baseSha headSha issueContract].include?(key) }.merge(
    "schemaVersion" => 1, "status" => "passed",
    "runnerFiles" => %w[tools/run-repository-tests.sh tools/lib/run-repository-tests.rb].map { |path| {"path" => path, "digest" => "sha256:#{Digest::SHA256.file(File.join(repo, path)).hexdigest}"} },
    "suite" => {"path" => "tools/tests", "pattern" => "test-*.sh", "total" => 1, "passed" => 1, "failed" => 0},
    "tests" => [{"path" => test_path, "arguments" => [], "status" => "passed", "exitStatus" => 0,
      "outputDigest" => "sha256:#{Digest::SHA256.hexdigest("synthetic fixture")}", "startedAt" => started, "completedAt" => completed}],
    "acceptanceEvidence" => criteria.map { |entry| {"id" => entry.fetch("id"), "status" => "passed", "tests" => [test_path]} },
    "startedAt" => started, "completedAt" => completed)
  File.binwrite(File.join(root, "repository-tests.json"), JSON.generate(record))
  packet["repositoryTests"] = record
end
File.binwrite(packet_path, JSON.generate(packet))
RUBY
  reset_review_requested
  run_review claude
  ruby -rjson -rdigest - "$artifact_root" <<'RUBY'
root = ARGV.fetch(0)
packet_path = File.join(root, "review-packet.json")
packet = JSON.parse(File.binread(packet_path))
result = JSON.parse(File.binread(File.join(root, "review.json")))
expected_identity = packet.select { |key, _| %w[schemaVersion issue baseSha headSha verifySha].include?(key) }.merge(
  "reviewerModel" => "codex", "issueContractDigest" => packet.fetch("issueContract").fetch("digest"))
expected_identity["reviewPacketDigest"] = "sha256:#{Digest::SHA256.file(packet_path).hexdigest}" if packet.fetch("schemaVersion") == 2
abort "published scaffold identity differs" unless result.select { |key, _| expected_identity.key?(key) } == expected_identity
source = packet.key?("repositoryTests") ? "repository-tests.json" : "verify.json"
expected = packet.fetch("acceptanceCriteria").each_with_index.map { |entry, index| {"id" => entry.fetch("id"), "status" => "supported", "evidence" => ["#{source}#acceptanceEvidence/#{index}"]} }
abort "published scaffold assessment differs" unless result.fetch("acceptanceAssessment") == expected && result.fetch("verdict") == "approved"
RUBY
  assert_json "$artifact_root/review-receipt.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value["reviewerModel"] == "codex" && value["exitStatus"] == 0'
  assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:approved-for-merge"]'
done

# The same existing source is valid as a finding location, but never as AC
# evidence. Keep the valid mapping as well to prove additional sources reject.
ruby -rjson - "$artifact_root/review.json" "$artifact_root/fixture-review-result.json" <<'RUBY'
source, target = ARGV
result = JSON.parse(File.binread(source))
result["findings"] = [{"severity" => "low", "category" => "maintainability", "file" => "tools/lib/review-contract.rb", "line" => 1,
  "title" => "Synthetic source finding", "evidence" => "fixture", "requiredChange" => "clarify later"}]
File.binwrite(target, JSON.generate(result))
RUBY
reset_review_requested
run_review claude
ruby -rjson -e 'abort "published Result differs from fixture" unless JSON.parse(File.binread(ARGV[0])) == JSON.parse(File.binread(ARGV[1]))' \
  "$artifact_root/fixture-review-result.json" "$artifact_root/review.json"
ruby -rjson - "$artifact_root/fixture-review-result.json" <<'RUBY'
path = ARGV.fetch(0)
result = JSON.parse(File.binread(path))
result.fetch("acceptanceAssessment").fetch(1).fetch("evidence") << "tools/lib/review-contract.rb"
File.binwrite(path, JSON.generate(result))
RUBY
reset_review_requested
assert_fails 'Codex source-path AC evidence is still rejected by the unchanged validator' run_review claude
[[ $(cat "$workspace/output") == *'result.acceptanceAssessment[1].evidence[1] is not readable without following links'* ]] || { cat "$workspace/output" >&2; exit 1; }
[[ ! -e "$artifact_root/review.json" && ! -e "$artifact_root/review-receipt.json" ]]
assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:blocked:review"]'
rm "$artifact_root/fixture-review-result.json" "$artifact_root/repository-tests.json"
cp "$workspace/scaffold-verify.before" "$artifact_root/verify.json"
cp "$workspace/scaffold-diff.before" "$artifact_root/review.diff"
restore_default_contract
write_packet codex claude
echo 'PASS: Codex exact scaffold, ordered multi-AC evidence, v1/v2 identity, publication and source-path rejection'

# RED was observed with the previous assertion while the production tool was absent.
export FAKE_REVIEWER_MODE=approved
write_result approved
LOW_FINDING='[{"severity":"low","category":"correctness","file":"docs/README.md","line":1,"title":"Nonblocking improvement","evidence":"fixture","requiredChange":"clarify later"}]' RESULT="$workspace/result.json" ruby -rjson -e 'path = ENV.fetch("RESULT"); value = JSON.parse(File.read(path)); value["findings"] = JSON.parse(ENV.fetch("LOW_FINDING")); File.write(path, JSON.generate(value))'
reset_review_requested
run_review
assert_json "$artifact_root/review.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value["verdict"] == "approved" && value["headSha"] =~ /\A[0-9a-f]{40}\z/ && value["findings"] == [{"severity" => "low", "category" => "correctness", "file" => "docs/README.md", "line" => 1, "title" => "Nonblocking improvement", "evidence" => "fixture", "requiredChange" => "clarify later"}]'
ISSUE="$issue" HEAD="$head_sha" PACKET_DIGEST="$(digest "$artifact_root/review-packet.json")" REVIEW_DIGEST="$(digest "$artifact_root/review.json")" assert_json "$artifact_root/review-receipt.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value["schemaVersion"] == 1 && value["issue"] == Integer(ENV.fetch("ISSUE")) && value["headSha"] == ENV.fetch("HEAD") && value["primaryModel"] == "codex" && value["reviewerModel"] == "claude" && value["exitStatus"] == 0 && value["reviewPacketDigest"] == ENV.fetch("PACKET_DIGEST") && value["publishedReviewDigest"] == ENV.fetch("REVIEW_DIGEST") && value["validatedResultDigest"] == ENV.fetch("REVIEW_DIGEST")'
assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:approved-for-merge"]'
[[ "$(cat "$FAKE_REVIEWER_LOG")" == *"--print"* ]] || { echo 'Claude was not invoked noninteractively' >&2; exit 1; }
[[ "$(cat "$FAKE_REVIEWER_LOG")" == *"Evidence references must be relative to the packet's canonical Issue/Head artifact directory"* ]] || { echo 'Claude was not told how to emit validator-readable evidence references' >&2; exit 1; }
[[ "$(cat "$FAKE_REVIEWER_LOG")" == *"An approved verdict may retain low-severity findings"* ]] || { echo 'Claude was not told that approved reviews may preserve low findings' >&2; exit 1; }

reset_review_requested
export FAKE_REVIEWER_MODE=envelope
write_result approved
run_review
assert_json "$artifact_root/review.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value.keys.sort == %w[acceptanceAssessment baseSha findings headSha issue issueContractDigest reviewedAt reviewerModel schemaVersion verdict verifySha].sort'

reset_review_requested
export FAKE_REVIEWER_MODE=approved
write_result approved
MEDIUM_FINDING='[{"severity":"medium","category":"correctness","file":"docs/README.md","line":1,"title":"Blocking issue","evidence":"fixture","requiredChange":"fix it"}]' RESULT="$workspace/result.json" ruby -rjson -e 'path = ENV.fetch("RESULT"); value = JSON.parse(File.read(path)); value["findings"] = JSON.parse(ENV.fetch("MEDIUM_FINDING")); File.write(path, JSON.generate(value))'
assert_fails 'approved reviewer result with a medium finding is rejected' run_review
[[ ! -e "$artifact_root/review.json" ]]
assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:blocked:review"]'

reset_review_requested
: > "$FAKE_REVIEWER_LOG"
export FAKE_REVIEWER_MODE=changes
write_result changes-requested
run_review
assert_json "$artifact_root/review.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value["verdict"] == "changes-requested" && value["findings"].length == 1'
assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:changes-requested"]'

reset_review_requested
export FAKE_REVIEWER_MODE=warning
write_result approved
assert_fails 'a warning before the reviewer JSON is rejected, not cleaned' run_review
[[ ! -e "$artifact_root/review.json" && ! -e "$artifact_root/review-receipt.json" ]] || { echo 'a warning-prefixed review published an artifact' >&2; exit 1; }
assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:blocked:review"]'
# The logged invocation spans several lines because the prompt is multiline; check the whole entry.
[[ "$(cat "$FAKE_REVIEWER_LOG")" == *'--strict-mcp-config --mcp-config {"mcpServers":{}} --allowedTools Read'* ]] || { echo 'Claude reviewer did not use an empty strict MCP configuration' >&2; exit 1; }

reset_review_requested
export FAKE_REVIEWER_MODE=malformed
printf '{not json' > "$workspace/result.json"
export FAKE_REVIEWER_RESULT="$workspace/result.json"
assert_fails 'malformed reviewer JSON is rejected' run_review
[[ ! -e "$artifact_root/review.json" ]]
assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:blocked:review"]'

reset_review_requested
export FAKE_REVIEWER_MODE=mismatch
write_result approved
HEAD="$head_sha" RESULT="$workspace/result.json" ruby -rjson -e 'path = ENV.fetch("RESULT"); value = JSON.parse(File.read(path)); value["headSha"] = "0" * 40; File.write(path, JSON.generate(value))'
assert_fails 'mismatched reviewer Head SHA is rejected' run_review
[[ ! -e "$artifact_root/review.json" ]]

reset_review_requested
export FAKE_REVIEWER_MODE=hang
export FAKE_REVIEWER_PID_FILE="$workspace/hanging-reviewer.pid"
export FAKE_REVIEWER_SIGNAL_FILE="$workspace/hanging-reviewer.signal"
export FAKE_REVIEWER_DESCENDANT_PID_FILE="$workspace/hanging-reviewer-descendant.pid"
export FAKE_REVIEWER_DESCENDANT_SIGNAL_FILE="$workspace/hanging-reviewer-descendant.signal"
IOS_TEMPLATE_REVIEW_TIMEOUT_SECONDS=1 IOS_TEMPLATE_REVIEW_TERM_GRACE_SECONDS=1 \
  assert_fails 'reviewer watchdog terminates a real hanging process group and becomes blocked review' run_review
OUTPUT="$workspace/output" assert_json "$FAKE_GH_LABELS_FILE" 'labels=JSON.parse(File.read(ARGV[0])); abort "timeout labels=#{labels.inspect}; output=#{File.read(ENV.fetch("OUTPUT"))}" unless labels == ["state:blocked:review"]'
[[ "$(cat "$FAKE_REVIEWER_SIGNAL_FILE")" == TERM ]] || { echo 'hanging reviewer did not receive TERM' >&2; exit 1; }
[[ "$(cat "$FAKE_REVIEWER_DESCENDANT_SIGNAL_FILE")" == TERM ]] || { echo 'hanging reviewer descendant did not receive TERM' >&2; exit 1; }
reviewer_pid=$(cat "$FAKE_REVIEWER_PID_FILE")
if kill -0 "$reviewer_pid" 2>/dev/null; then
  echo 'hanging reviewer survived the watchdog' >&2
  exit 1
fi
reviewer_descendant_pid=$(cat "$FAKE_REVIEWER_DESCENDANT_PID_FILE")
for _ in {1..20}; do
  kill -0 "$reviewer_descendant_pid" 2>/dev/null || break
  sleep 0.1
done
if kill -0 "$reviewer_descendant_pid" 2>/dev/null; then
  echo 'hanging reviewer descendant survived the watchdog' >&2
  exit 1
fi
unset FAKE_REVIEWER_PID_FILE FAKE_REVIEWER_SIGNAL_FILE FAKE_REVIEWER_DESCENDANT_PID_FILE FAKE_REVIEWER_DESCENDANT_SIGNAL_FILE

reset_review_requested
export FAKE_REVIEWER_MODE=hang
export FAKE_REVIEWER_PID_FILE="$workspace/interrupted-reviewer.pid"
export FAKE_REVIEWER_SIGNAL_FILE="$workspace/interrupted-reviewer.signal"
export FAKE_REVIEWER_DESCENDANT_PID_FILE="$workspace/interrupted-reviewer-descendant.pid"
export FAKE_REVIEWER_DESCENDANT_SIGNAL_FILE="$workspace/interrupted-reviewer-descendant.signal"
export FAKE_REVIEWER_WATCHDOG_PID_FILE="$workspace/interrupted-reviewer-watchdog.pid"
export FAKE_REVIEWER_IGNORE_TERM=1
IOS_TEMPLATE_REVIEW_TIMEOUT_SECONDS=30 IOS_TEMPLATE_REVIEW_TERM_GRACE_SECONDS=1 run_review >"$workspace/interrupted-review.out" 2>&1 &
interrupted_review_pid=$!
for _ in {1..100}; do
  [[ -s "$FAKE_REVIEWER_WATCHDOG_PID_FILE" && -s "$FAKE_REVIEWER_DESCENDANT_PID_FILE" ]] && break
  sleep 0.05
done
[[ -s "$FAKE_REVIEWER_WATCHDOG_PID_FILE" ]] || { echo 'review watchdog PID was not published' >&2; exit 1; }
kill -TERM "$(cat "$FAKE_REVIEWER_WATCHDOG_PID_FILE")"
if wait "$interrupted_review_pid"; then
  echo 'interrupted review unexpectedly succeeded' >&2
  exit 1
fi
for _ in {1..20}; do
  reviewer_pid=$(cat "$FAKE_REVIEWER_PID_FILE")
  reviewer_descendant_pid=$(cat "$FAKE_REVIEWER_DESCENDANT_PID_FILE")
  if ! kill -0 "$reviewer_pid" 2>/dev/null && ! kill -0 "$reviewer_descendant_pid" 2>/dev/null; then break; fi
  sleep 0.1
done
[[ "$(cat "$FAKE_REVIEWER_SIGNAL_FILE")" == TERM ]] || { echo 'interrupted reviewer did not receive TERM' >&2; exit 1; }
[[ "$(cat "$FAKE_REVIEWER_DESCENDANT_SIGNAL_FILE")" == TERM ]] || { echo 'interrupted reviewer descendant did not receive TERM' >&2; exit 1; }
! kill -0 "$reviewer_pid" 2>/dev/null || { echo 'interrupted reviewer survived' >&2; exit 1; }
! kill -0 "$reviewer_descendant_pid" 2>/dev/null || { echo 'interrupted reviewer descendant survived' >&2; exit 1; }
unset FAKE_REVIEWER_PID_FILE FAKE_REVIEWER_SIGNAL_FILE FAKE_REVIEWER_DESCENDANT_PID_FILE FAKE_REVIEWER_DESCENDANT_SIGNAL_FILE FAKE_REVIEWER_WATCHDOG_PID_FILE FAKE_REVIEWER_IGNORE_TERM

reset_review_requested
export FAKE_REVIEWER_MODE=write
export FAKE_REVIEWER_WRITE_PATH="$artifact_root/reviewer-write.txt"
write_result approved
assert_fails 'reviewer write attempt is rejected' run_review
[[ -f "$FAKE_REVIEWER_WRITE_PATH" && ! -e "$artifact_root/review.json" ]]
assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:blocked:review"]'
unset FAKE_REVIEWER_WRITE_PATH

reset_review_requested
enable_grok_route
write_packet codex claude
assert_fails 'a Grok-authorized contract rejects a forged default reviewer packet' run_review
[[ ! -e "$artifact_root/review.json" ]]
write_packet codex cursor-grok-4.6-xhigh
fake_cursor_home="$workspace/fake-cursor-home"
mkdir -p "$fake_cursor_home"
touch "$fake_cursor_home/low-finding"
HOME="$fake_cursor_home" run_review
rm -f "$fake_cursor_home/low-finding"
assert_json "$artifact_root/review.json" 'value = JSON.parse(File.read(ARGV[0])); expected = [{"severity" => "low", "category" => "maintainability", "file" => "docs/README.md", "line" => 1, "title" => "Nonblocking Grok improvement", "evidence" => "fixture", "requiredChange" => "clarify later"}]; abort unless value["reviewerModel"] == "cursor-grok-4.6-xhigh" && value["verdict"] == "approved" && value["findings"] == expected'
assert_json "$artifact_root/review-receipt.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value["primaryModel"] == "codex" && value["reviewerModel"] == "cursor-grok-4.6-xhigh" && value["reviewerLauncher"] == "tools/request-grok-review.sh" && value.keys.none? { |key| key.downcase.include?("account") || key.downcase.include?("token") }'
assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:approved-for-merge"]'
[[ "$(cat "$fake_cursor_home/cursor-reviewer.log")" == *"--mode ask"* && "$(cat "$fake_cursor_home/cursor-reviewer.log")" == *"--model cursor-grok-4.6-xhigh"* ]] || { echo 'Grok was not invoked through the exact read-only model route' >&2; exit 1; }
[[ "$(cat "$fake_cursor_home/cursor-reviewer.log")" == *"Complete one bounded review pass and return the final JSON within 480 seconds"* ]] || { echo 'Grok was not given the bounded review deadline' >&2; exit 1; }
[[ "$(cat "$fake_cursor_home/cursor-reviewer.log")" == *"preserve every low finding exactly instead of omitting or reclassifying it"* ]] || { echo 'Grok was not told to preserve low findings in approved results' >&2; exit 1; }
[[ "$(cat "$fake_cursor_home/cursor-reviewer.log")" == *"Exact result identity fields:"* && "$(cat "$fake_cursor_home/cursor-reviewer.log")" == *"Exact ordered acceptance IDs and evidence references:"* ]] || { echo 'Grok was not given the deterministic result scaffold' >&2; exit 1; }
reset_review_requested
: > "$fake_cursor_home/narrate"
HOME="$fake_cursor_home" run_review
rm -f "$fake_cursor_home/narrate"
assert_json "$artifact_root/review.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value["reviewerModel"] == "cursor-grok-4.6-xhigh" && value["verdict"] == "approved"'
assert_json "$artifact_root/review-receipt.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value["reviewerModel"] == "cursor-grok-4.6-xhigh" && value["exitStatus"] == 0'
restore_default_contract

reset_review_requested
set_anchor external-attempt
write_packet claude codex
export GH_TOKEN=must-not-reach-reviewer
export SUPABASE_ACCESS_TOKEN=must-not-reach-reviewer
run_review claude
unset GH_TOKEN SUPABASE_ACCESS_TOKEN
assert_json "$artifact_root/review.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value["reviewerModel"] == "codex" && value["verdict"] == "approved"'
assert_json "$artifact_root/review-receipt.json" 'value = JSON.parse(File.read(ARGV[0])); abort unless value["primaryModel"] == "claude" && value["reviewerModel"] == "codex" && value["reviewerLauncher"] == "tools/request-codex-review.sh"'

reset_review_requested
set_anchor 'specs/acceptance.md#1'
write_packet claude codex
export FAKE_GH_EDIT_FAIL=1
assert_fails 'transition failure leaves a reusable canonical review' run_review claude
unset FAKE_GH_EDIT_FAIL
[[ -f "$artifact_root/review.json" ]]
cp "$repo_root/tools/tests/fixtures/cross-model-review/codex-must-not-run" "$fake_bin/codex"
chmod +x "$fake_bin/codex"
run_review claude
assert_json "$FAKE_GH_LABELS_FILE" 'abort unless JSON.parse(File.read(ARGV[0])) == ["state:approved-for-merge"]'
run_review claude

# A schema-valid result without an exact launcher receipt must never be treated
# as proof that the opposite model ran.
clear_published_review
printf '["state:review-requested"]' > "$FAKE_GH_LABELS_FILE"
write_packet codex claude
write_result approved
cp "$workspace/result.json" "$artifact_root/review.json"
: > "$FAKE_REVIEWER_LOG"
assert_fails 'a preseeded schema-valid review without a launcher receipt is rejected' run_review codex
[[ ! -s "$FAKE_REVIEWER_LOG" ]] || { echo 'preseeded review unexpectedly launched or bypassed provenance handling' >&2; exit 1; }

# A receipt whose bound review digest was forged must not enable recovery.
cat > "$artifact_root/review-receipt.json" <<JSON
{"schemaVersion":1,"issue":$issue,"headSha":"$head_sha","primaryModel":"codex","reviewerModel":"claude","launcher":"tools/cross-model-review.sh","launcherDigest":"sha256:$(printf '0%.0s' {1..64})","reviewerLauncher":"tools/cross-model-review.sh","reviewerLauncherDigest":"sha256:$(printf '0%.0s' {1..64})","reviewPacketDigest":"$(digest "$artifact_root/review-packet.json")","validatedResultDigest":"$(digest "$artifact_root/review.json")","publishedReviewDigest":"sha256:$(printf '0%.0s' {1..64})","startedAt":"2026-08-24T00:00:00Z","completedAt":"2026-08-24T00:01:00Z","exitStatus":0}
JSON
assert_fails 'a forged receipt cannot authorize an existing review' run_review codex

echo 'PASS: default and user-approved Grok opposite-model execution receipts, approved, envelope, changes-requested, malformed, SHA mismatch, timeout, interrupt cleanup, write-attempt, native hardened Codex sandbox probes, and exact recovery cases'
