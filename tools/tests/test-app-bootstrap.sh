#!/usr/bin/env bash
set -euo pipefail

source "${BASH_SOURCE[0]%${BASH_SOURCE[0]##*/}}lib/prerequisites.sh"
require_test_commands "$0" rg git jq ruby swift python3 /usr/bin/xcrun
require_test_python_tomllib "$0"

# Git 2.54 runs `git maintenance run --auto --detach` after a commit, and its default geometric strategy
# repacks in the background while this test removes its temporary seed and clones. Every git this test
# and its children run keeps the caller's settings, skips automatic maintenance, and would run any that
# still starts in the foreground.
disable_git_auto_maintenance() {
  local count=${GIT_CONFIG_COUNT:-0} setting
  [[ "$count" =~ ^(0|[1-9][0-9]*)$ ]] || { echo "GIT_CONFIG_COUNT is not a count: $count" >&2; return 1; }
  for setting in maintenance.auto=false maintenance.autoDetach=false gc.auto=0 gc.autoDetach=false; do
    export "GIT_CONFIG_KEY_$count=${setting%%=*}" "GIT_CONFIG_VALUE_$count=${setting#*=}"
    count=$((count + 1))
  done
  export GIT_CONFIG_COUNT=$count
}
disable_git_auto_maintenance

# A suite runs one scenario set in its own fixtures. A group runs several suites in order; the repository
# suite runs `core` here and each other group through its own tools/tests/test-app-bootstrap-*.sh entrypoint,
# so every entrypoint stays well inside the targeted per-test limit. `all` runs every suite once.
mode="${1:-}"
group_suites=""
case "$mode" in
  validation|transform|transaction|trunk-default|cleanup-failure|safety-rejection|safety-rerun) ;;
  core) group_suites="validation transaction trunk-default cleanup-failure" ;;
  safety) group_suites="safety-rejection safety-rerun" ;;
  all) group_suites="validation transform transaction trunk-default cleanup-failure safety-rejection safety-rerun" ;;
  *)
    echo "usage: $0 validation|transform|transaction|trunk-default|cleanup-failure|safety-rejection|safety-rerun|core|safety|all" >&2
    exit 64
    ;;
esac

source_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
root="$source_root"
cd "$source_root"
source "$source_root/tools/lib/bounded-command.sh"

manifest="Config/template-identity.json"
bootstrap="tools/bootstrap-app.swift"
output="$(mktemp -t app-bootstrap-output.XXXXXX)"
errors="$(mktemp -t app-bootstrap-errors.XXXXXX)"
fixture=""
escaped_fixture=""
seed_parent=""
xcode_record_dir=""
xcode_list_parent=""
trap 'rm -f "$output" "$errors"; [[ -z "$fixture" ]] || rm -rf "$fixture"; [[ -z "$escaped_fixture" ]] || rm -rf "$escaped_fixture"; [[ -z "$seed_parent" ]] || rm -rf "$seed_parent"; [[ -z "$xcode_list_parent" ]] || rm -rf "$xcode_list_parent"; [[ -z "$xcode_record_dir" ]] || rm -rf "$xcode_record_dir"' EXIT

# A derived repository builds one seed for a whole group run and passes it to each suite, which
# first proves the seed is still a clean repository directory at the same Head.
verify_shared_seed() {
  local seed="$1" expected_head="$2"
  [[ "$seed" == /* && -d "$seed/.git" && ! -L "$seed" ]] || { echo 'shared bootstrap seed is not a repository directory' >&2; exit 1; }
  [[ -z "$(git -C "$seed" status --porcelain --untracked-files=all)" ]] || { echo 'shared bootstrap seed has local changes' >&2; exit 1; }
  [[ "$(git -C "$seed" rev-parse HEAD)" == "$expected_head" ]] || { echo 'shared bootstrap seed Head changed' >&2; exit 1; }
  [[ ! -e "$seed/Config/app-identity.json" && ! -L "$seed/Config/app-identity.json" ]] || { echo 'shared bootstrap seed no longer has the template identity' >&2; exit 1; }
}
if [[ -n "$group_suites" ]]; then
  if [[ -f "$source_root/Config/app-identity.json" && ! -L "$source_root/Config/app-identity.json" && -z "${IOS_TEMPLATE_BOOTSTRAP_SEED-}" ]]; then
    seed_parent="$(mktemp -d -t app-bootstrap-seed.XXXXXX)"
    IOS_TEMPLATE_BOOTSTRAP_SEED="$(ruby "$source_root/tools/tests/lib/bootstrap-fixture.rb" create "$source_root" "$seed_parent/repository")"
    IOS_TEMPLATE_BOOTSTRAP_SEED_HEAD="$(git -C "$IOS_TEMPLATE_BOOTSTRAP_SEED" rev-parse HEAD)"
    export IOS_TEMPLATE_BOOTSTRAP_SEED IOS_TEMPLATE_BOOTSTRAP_SEED_HEAD
  fi
  for suite in $group_suites; do
    [[ -z "${IOS_TEMPLATE_BOOTSTRAP_SEED-}" ]] || verify_shared_seed "$IOS_TEMPLATE_BOOTSTRAP_SEED" "$IOS_TEMPLATE_BOOTSTRAP_SEED_HEAD"
    bash "$0" "$suite"
  done
  [[ -z "${IOS_TEMPLATE_BOOTSTRAP_SEED-}" ]] || verify_shared_seed "$IOS_TEMPLATE_BOOTSTRAP_SEED" "$IOS_TEMPLATE_BOOTSTRAP_SEED_HEAD"
  echo "$mode app bootstrap tests passed"
  exit 0
fi

# #372 (D-084): each suite runs xcodebuild through a recorder that is first on PATH. The recorder passes every call
# to /usr/bin/xcodebuild unchanged. For each -list call it records the IDEDerivedDataPathOverride locations and the
# folder names Xcode gives the project in its DerivedData, computed from the project path without another
# listing. verify_xcode_list_calls then requires the expected number of -list calls, exactly one
# override per call inside a temporary folder that is gone again, and no folder for the project in
# ~/Library/Developer/Xcode/DerivedData. Empty fields are recorded as "-" so the tab-separated fields stay in place.
xcode_record_dir="$(mktemp -d -t app-bootstrap-xcodebuild.XXXXXX)"
mkdir "$xcode_record_dir/bin"
: >"$xcode_record_dir/calls"
cat >"$xcode_record_dir/bin/xcodebuild" <<'RECORDER'
#!/bin/bash
set -u
record="$IOS_TEMPLATE_BOOTSTRAP_XCODE_RECORD"
listing=false
project=''
override_count=0
override='-'
previous=''
for argument in "$@"; do
  case "$argument" in
    -list) listing=true ;;
    -IDEDerivedDataPathOverride=*)
      override_count=$((override_count + 1))
      override="${argument#-IDEDerivedDataPathOverride=}"
      ;;
  esac
  [[ "$previous" != -project ]] || project="$argument"
  previous="$argument"
done
/usr/bin/xcodebuild "$@"
status=$?
if [[ "$listing" == true ]]; then
  name='-'
  if [[ $status -eq 0 && -n "$project" ]]; then
    # Xcode names a project's DerivedData folder "<project>-<hash>", where the hash is the MD5 of the project path
    # as given (made absolute against the working directory) written as two 14-letter base-26 halves. Both that
    # path and its physical form are named, so no second xcodebuild -list call is needed (#429).
    [[ "$project" == /* ]] || project="$PWD/$project"
    name="$(/usr/bin/env -i /usr/bin/ruby --disable-gems -rdigest -e '
      def folder(path)
        digest = Digest::MD5.digest(path)
        letters = Array.new(28)
        value = digest[0, 8].unpack("Q>")[0]
        13.downto(0) { |index| letters[index] = (97 + value % 26).chr; value /= 26 }
        value = digest[8, 8].unpack("Q>")[0]
        27.downto(14) { |index| letters[index] = (97 + value % 26).chr; value /= 26 }
        File.basename(path, ".xcodeproj") + "-" + letters.join
      end
      path = ARGV.fetch(0)
      physical = File.join(File.realpath(File.dirname(path)), File.basename(path))
      puts [folder(path), folder(physical)].uniq.join(",")' "$project")" || name='?unknown'
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$status" "$override_count" "${override:--}" "$name" "${project:--}" >>"$record/calls"
fi
exit "$status"
RECORDER
chmod +x "$xcode_record_dir/bin/xcodebuild"
export IOS_TEMPLATE_BOOTSTRAP_XCODE_RECORD="$xcode_record_dir"
export PATH="$xcode_record_dir/bin:$PATH"
xcode_default_derived_data="$(python3 -c 'import os, pwd; print(os.path.join(pwd.getpwuid(os.getuid()).pw_dir, "Library/Developer/Xcode/DerivedData"))')"

verify_xcode_list_calls() {
  local expected="$1" calls=0 problems=0 status count override name project parent project_name
  while IFS=$'\t' read -r status count override name project; do
    calls=$((calls + 1))
    parent="${override%/DerivedData}"
    if [[ "$count" != 1 ]]; then
      echo "xcodebuild -list passed $count IDEDerivedDataPathOverride locations: $project" >&2
      problems=$((problems + 1))
    elif [[ "$override" != /*/DerivedData || ( "${parent##*/}" != ios-template-bootstrap.* && "${parent##*/}" != app-bootstrap-xcode-list.* ) ]]; then
      echo "xcodebuild -list DerivedData override is not in the run's temporary folder: $override" >&2
      problems=$((problems + 1))
    elif [[ -e "$parent" || -L "$parent" ]]; then
      echo "temporary folder of the xcodebuild -list DerivedData override was not removed: $parent" >&2
      problems=$((problems + 1))
    fi
    project_name="${project##*/}"
    project_name="${project_name%.xcodeproj}"
    if [[ "$status" == 0 && ! "$name" =~ ^${project_name}-[a-z]{28}(,${project_name}-[a-z]{28})?$ ]]; then
      echo "could not compute the DerivedData folder name of $project: $name" >&2
      problems=$((problems + 1))
    elif [[ "$name" != - ]]; then
      local folder
      for folder in ${name//,/ }; do
        if [[ -e "$xcode_default_derived_data/$folder" || -L "$xcode_default_derived_data/$folder" ]]; then
          echo "xcodebuild -list left a DerivedData folder: $xcode_default_derived_data/$folder" >&2
          problems=$((problems + 1))
        fi
      done
    fi
  done <"$xcode_record_dir/calls"
  if [[ $calls -ne $expected ]]; then
    echo "expected $expected xcodebuild -list calls, recorded $calls" >&2
    problems=$((problems + 1))
  fi
  [[ $problems -eq 0 ]] || exit 1
}

if [[ -f "$source_root/Config/app-identity.json" && ! -L "$source_root/Config/app-identity.json" ]]; then
  if [[ -n "${IOS_TEMPLATE_BOOTSTRAP_SEED-}" ]]; then
    verify_shared_seed "$IOS_TEMPLATE_BOOTSTRAP_SEED" "${IOS_TEMPLATE_BOOTSTRAP_SEED_HEAD-}"
    root="$IOS_TEMPLATE_BOOTSTRAP_SEED"
  else
    seed_parent="$(mktemp -d -t app-bootstrap-seed.XXXXXX)"
    root="$(ruby "$source_root/tools/tests/lib/bootstrap-fixture.rb" create "$source_root" "$seed_parent/repository")"
  fi
  cd "$root"
fi

set_clone_default_for_detached_root() {
  local clone="$1"
  if ! git -C "$root" symbolic-ref --quiet HEAD >/dev/null 2>&1; then
    git -C "$clone" update-ref refs/remotes/origin/main "$(git -C "$clone" rev-parse HEAD)"
    git -C "$clone" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  fi
}

# One shasum process hashes the sorted list (#327): the per-file lines and the digest are the same as one
# shasum per file, but the validation suite no longer grows by a process per file for every invalid case.
fixture_hash() {
  {
    find TemplateApp TemplateAppTests TemplateAppUITests TemplateApp.xcodeproj Config specs docs -type f -print
    printf '%s\n' AGENTS.md
  } | LC_ALL=C sort | tr '\n' '\0' | xargs -0 shasum | shasum | awk '{print $1}'
}

source_tree_digest() {
  git ls-files -z | while IFS= read -r -d '' path; do
    if [[ -L "$path" ]]; then
      printf 'symlink %s %s\n' "$path" "$(readlink "$path")"
    else
      shasum "$path"
    fi
  done | shasum | awk '{print $1}'
}

repository_content_digest() {
  python3 - "$1" <<'PY'
import hashlib
import os
import sys

root = os.path.abspath(sys.argv[1])
digest = hashlib.sha256()
for directory, names, files in os.walk(root, topdown=True, followlinks=False):
    names[:] = sorted(name for name in names if not (directory == root and name == ".git"))
    for name in sorted(files):
        path = os.path.join(directory, name)
        relative = os.path.relpath(path, root).encode()
        digest.update(relative + b"\0")
        if os.path.islink(path):
            digest.update(b"symlink\0" + os.readlink(path).encode() + b"\0")
        else:
            with open(path, "rb") as source:
                digest.update(source.read())
print(digest.hexdigest())
PY
}

historical_plan_digest() {
  python3 - "$1/docs/superpowers/plans" <<'PY'
import hashlib
import os
import sys

root = os.path.abspath(sys.argv[1])
digest = hashlib.sha256()
for directory, _, files in os.walk(root):
    for name in sorted(files):
        path = os.path.join(directory, name)
        digest.update(os.path.relpath(path, root).encode() + b"\0")
        with open(path, "rb") as source:
            digest.update(source.read())
print(digest.hexdigest())
PY
}

# The derived declaration keeps the source bytes except the two name values, which gain the display name.
expect_dedicated_simulator_names() {
  local repository="$1" display_name="$2"
  ruby -rjson - "$root/Config/dedicated-simulators.json" "$repository/Config/dedicated-simulators.json" "$display_name" <<'RUBY' || {
source_path, transformed_path, display_name = ARGV
source = File.read(source_path)
expected = JSON.parse(source)["devices"].map { |device| device["name"] }.inject(source) do |text, name|
  text.sub(%Q("name": "#{name}"), %Q("name": #{JSON.generate(name.sub(/\AiOS-Template /, "#{display_name} "))}))
end
transformed = File.read(transformed_path)
names = JSON.parse(transformed)["devices"].map { |device| device["name"] }
abort "derived declaration differs" unless transformed == expected && names == ["#{display_name} iPhone 17 Pro", "#{display_name} iPad Pro 13-inch (M5)"]
RUBY
    echo "bootstrap did not name the dedicated Simulators for $display_name" >&2
    exit 1
  }
}

new_safety_fixture() {
  local label="$1"
  fixture="$(mktemp -d -t "app-bootstrap-${label}.XXXXXX")"
  rm -rf "$fixture"
  git clone --no-local "$root" "$fixture" >/dev/null
  set_clone_default_for_detached_root "$fixture"
  git -C "$fixture" checkout -b "codex/safety-${label}" >/dev/null
  cp "$root/tools/bootstrap-app.swift" "$fixture/tools/bootstrap-app.swift"
  if ! git -C "$fixture" diff --quiet -- tools/bootstrap-app.swift; then
    git -C "$fixture" add -- tools/bootstrap-app.swift
    git -C "$fixture" -c user.name='Bootstrap Test' -c user.email='bootstrap-test@example.invalid' \
      commit -m 'test: install current bootstrap helper' >/dev/null
  fi
}

commit_fixture_paths() {
  local message="$1"
  shift
  git -C "$fixture" add -- "$@"
  git -C "$fixture" -c user.name='Bootstrap Test' -c user.email='bootstrap-test@example.invalid' \
    commit -m "$message" >/dev/null
}

expect_bootstrap_rejection_without_mutation() {
  local label="$1"
  shift
  local before_status before_head before_digest after_status after_head after_digest status
  before_status="$(git -C "$fixture" status --porcelain=v1)"
  before_head="$(git -C "$fixture" rev-parse HEAD)"
  before_digest="$(repository_content_digest "$fixture")"
  set +e
  (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "$@"
  ) >"$output" 2>"$errors"
  status=$?
  set -e
  after_status="$(git -C "$fixture" status --porcelain=v1)"
  after_head="$(git -C "$fixture" rev-parse HEAD)"
  after_digest="$(repository_content_digest "$fixture")"

  [[ $status -ne 0 ]] || {
    echo "rejected safety case unexpectedly succeeded: $label" >&2
    exit 1
  }
  [[ "$before_status" == "$after_status" ]] || {
    echo "rejected safety case changed git status: $label" >&2
    exit 1
  }
  [[ "$before_head" == "$after_head" ]] || {
    echo "rejected safety case changed HEAD: $label" >&2
    exit 1
  }
  [[ "$before_digest" == "$after_digest" ]] || {
    echo "rejected safety case changed repository content: $label" >&2
    exit 1
  }
  rm -rf "$fixture"
  fixture=''
}

garden_notes_arguments=(
  --display-name 'Garden Notes'
  --module-name 'GardenNotes'
  --app-slug 'garden-notes'
  --bundle-id 'com.yuto.GardenNotes'
)

validate() {
  swift "$bootstrap" validate --manifest "$manifest" "$@" >"$output" 2>"$errors"
}

expect_valid() {
  if ! validate \
    --display-name 'Garden Notes' \
    --module-name 'GardenNotes' \
    --app-slug 'garden-notes' \
    --bundle-id 'com.yuto.GardenNotes'; then
    echo "valid case failed: $(<"$errors")" >&2
    exit 1
  fi

  local expected='{"appSlug":"garden-notes","bundleId":"com.yuto.GardenNotes","displayName":"Garden Notes","moduleName":"GardenNotes"}'
  local actual
  actual="$(<"$output")"
  [[ "$actual" == "$expected" ]] || {
    echo "valid case emitted unexpected JSON: $actual" >&2
    exit 1
  }
}

expect_valid_case() {
  local label="$1"
  shift

  if ! validate "$@"; then
    echo "valid case failed: $label: $(<"$errors")" >&2
    exit 1
  fi
}

expect_invalid() {
  local label="$1"
  shift
  local before after status
  before="$(fixture_hash)"
  set +e
  validate "$@"
  status=$?
  set -e
  after="$(fixture_hash)"

  [[ $status -ne 0 ]] || {
    echo "invalid case unexpectedly succeeded: $label" >&2
    exit 1
  }
  [[ "$before" == "$after" ]] || {
    echo "invalid case changed fixture: $label" >&2
    exit 1
  }
}

if [[ "$mode" == "safety-rejection" ]]; then
  new_safety_fixture dirty
  printf 'caller-owned\n' >"$fixture/dirty.txt"
  expect_bootstrap_rejection_without_mutation 'dirty worktree' "${garden_notes_arguments[@]}"

  new_safety_fixture default
  git -C "$fixture" branch trunk
  git -C "$fixture" update-ref refs/remotes/origin/trunk "$(git -C "$fixture" rev-parse HEAD)"
  git -C "$fixture" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
  git -C "$fixture" checkout trunk >/dev/null
  expect_bootstrap_rejection_without_mutation 'default branch' "${garden_notes_arguments[@]}"

  new_safety_fixture detached
  git -C "$fixture" checkout --detach >/dev/null
  expect_bootstrap_rejection_without_mutation 'detached caller' "${garden_notes_arguments[@]}"

  new_safety_fixture destination
  mkdir "$fixture/GardenNotes"
  printf 'collision\n' >"$fixture/GardenNotes/.keep"
  commit_fixture_paths 'test: add exact destination collision' GardenNotes/.keep
  expect_bootstrap_rejection_without_mutation 'precreated GardenNotes directory' "${garden_notes_arguments[@]}"

  new_safety_fixture bundle-drift
  python3 - "$fixture/TemplateApp.xcodeproj/project.pbxproj" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
content = path.read_text()
path.write_text(content.replace("PRODUCT_BUNDLE_IDENTIFIER = com.yuto.TemplateApp;", "PRODUCT_BUNDLE_IDENTIFIER = com.yuto.Drifted;", 1))
PY
  commit_fixture_paths 'test: drift source bundle anchor' TemplateApp.xcodeproj/project.pbxproj
  expect_bootstrap_rejection_without_mutation 'changed source Bundle ID' "${garden_notes_arguments[@]}"

  new_safety_fixture scheme-drift
  python3 - "$fixture/TemplateApp.xcodeproj/xcshareddata/xcschemes/TemplateApp.xcscheme" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
path.write_text(path.read_text().replace("TemplateApp", "BrokenScheme"))
PY
  commit_fixture_paths 'test: remove scheme source anchors' TemplateApp.xcodeproj/xcshareddata/xcschemes/TemplateApp.xcscheme
  expect_bootstrap_rejection_without_mutation 'missing Scheme anchor' "${garden_notes_arguments[@]}"

  new_safety_fixture schema-drift
  python3 - "$fixture/Config/template-identity.json" <<'PY'
import json
from pathlib import Path
import sys

path = Path(sys.argv[1])
manifest = json.loads(path.read_text())
manifest["schemaVersion"] = 2
path.write_text(json.dumps(manifest, indent=2) + "\n")
PY
  commit_fixture_paths 'test: drift manifest schema version' Config/template-identity.json
  expect_bootstrap_rejection_without_mutation 'manifest schemaVersion drift' "${garden_notes_arguments[@]}"

  new_safety_fixture live-path-drift
  python3 - "$fixture/Config/template-identity.json" <<'PY'
import json
from pathlib import Path
import sys

path = Path(sys.argv[1])
manifest = json.loads(path.read_text())
manifest["liveContentPaths"].remove("docs/README.md")
manifest["liveContentPaths"].append("docs/security.md")
path.write_text(json.dumps(manifest, indent=2) + "\n")
PY
  commit_fixture_paths 'test: drift manifest live content allowlist' Config/template-identity.json
  expect_bootstrap_rejection_without_mutation 'manifest liveContentPaths drift' "${garden_notes_arguments[@]}"

  new_safety_fixture case-collision
  mkdir "$fixture/gardennotes"
  printf 'case collision\n' >"$fixture/gardennotes/.keep"
  commit_fixture_paths 'test: add case-insensitive destination collision' gardennotes/.keep
  expect_bootstrap_rejection_without_mutation 'case-insensitive destination collision' "${garden_notes_arguments[@]}"

  new_safety_fixture symlink
  outside_file="$(mktemp -t app-bootstrap-symlink-target.XXXXXX)"
  printf 'outside\n' >"$outside_file"
  rm "$fixture/TemplateApp/ContentView.swift"
  ln -s "$outside_file" "$fixture/TemplateApp/ContentView.swift"
  commit_fixture_paths 'test: replace live source with escape symlink' TemplateApp/ContentView.swift
  expect_bootstrap_rejection_without_mutation 'symlink escape' "${garden_notes_arguments[@]}"
  rm -f "$outside_file"

  new_safety_fixture security-substitution
  python3 - "$fixture/docs/security.md" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
content = path.read_text()
app_store = "ios-template/template-app/app-store-connect/production/key-id"
cloudflare = "ios-template/template-app/cloudflare/production/api-token"
if content.count(app_store) != 1 or content.count(cloudflare) != 1:
    raise SystemExit("unexpected security fixture")
path.write_text(content.replace(app_store, cloudflare))
PY
  commit_fixture_paths 'test: substitute one security service anchor' docs/security.md
  expect_bootstrap_rejection_without_mutation 'security service substitution at constant total' "${garden_notes_arguments[@]}"

  new_safety_fixture security-drift
  printf 'ios-template/template-app/extra/production/key\n' >>"$fixture/docs/security.md"
  commit_fixture_paths 'test: add unexpected security source anchor' docs/security.md
  expect_bootstrap_rejection_without_mutation 'security anchor count drift' "${garden_notes_arguments[@]}"

  new_safety_fixture architecture-anchor-drift
  printf '\nTemplateApp\n' >>"$fixture/specs/architecture.md"
  commit_fixture_paths 'test: add unexpected architecture source anchor' specs/architecture.md
  expect_bootstrap_rejection_without_mutation 'architecture anchor count drift' "${garden_notes_arguments[@]}"
  grep -Fq 'required transformation anchor is missing' "$errors" || {
    echo "architecture drift failed for the wrong reason: $(<"$errors")" >&2
    exit 1
  }

  invalid_cases=(
    'slash|Garden/Notes|GardenNotes|garden-notes|com.yuto.GardenNotes'
    'dot-dot|Garden Notes|GardenNotes|garden..notes|com.yuto.GardenNotes'
    $'newline|Garden\nNotes|GardenNotes|garden-notes|com.yuto.GardenNotes'
    'shell-metacharacter|Garden Notes|GardenNotes|garden;touch-pwned|com.yuto.GardenNotes'
    'leading-digit-module|Garden Notes|1GardenNotes|garden-notes|com.yuto.GardenNotes'
    'swift-keyword|Garden Notes|class|garden-notes|com.yuto.GardenNotes'
    'source-name-no-op|Garden Notes|TemplateApp|garden-notes|com.yuto.GardenNotes'
    'source-slug-no-op|Garden Notes|GardenNotes|template-app|com.yuto.GardenNotes'
    'source-bundle-no-op|Garden Notes|GardenNotes|garden-notes|com.yuto.TemplateApp'
    'exact-source-identity|TemplateApp|TemplateApp|template-app|com.yuto.TemplateApp'
    'template-simulator-names|iOS-Template|TemplateNotes|template-notes|com.yuto.TemplateNotes'
    'protected-simulator-prefix|iOS-Template-Notes|TemplateNotes|template-notes|com.yuto.TemplateNotes'
  )
  for row in "${invalid_cases[@]}"; do
    IFS='|' read -r label invalid_display invalid_module invalid_slug invalid_bundle <<<"$row"
    new_safety_fixture "input-${label}"
    expect_bootstrap_rejection_without_mutation "$label input" \
      --display-name "$invalid_display" \
      --module-name "$invalid_module" \
      --app-slug "$invalid_slug" \
      --bundle-id "$invalid_bundle"
  done

  verify_xcode_list_calls 0
  echo 'safety rejection tests passed'
  exit 0
fi

if [[ "$mode" == "safety-rerun" ]]; then
  new_safety_fixture independent-bundle-segment
  independent_bundle_arguments=(
    --display-name 'Garden Notes'
    --module-name 'GardenNotes'
    --app-slug 'garden-notes'
    --bundle-id 'com.example.TemplateApp'
  )
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "${independent_bundle_arguments[@]}"
  ) >"$output" 2>"$errors"; then
    echo "valid independent TemplateApp Bundle segment failed: $(<"$errors")" >&2
    exit 1
  fi
  if ! swift "$root/tools/bootstrap-app.swift" audit \
    --root "$fixture" \
    --manifest "$fixture/Config/template-identity.json" \
    --module-name GardenNotes >"$output" 2>"$errors"; then
    echo "audit rejected a valid independent TemplateApp Bundle segment: $(<"$errors")" >&2
    exit 1
  fi
  python3 - "$fixture/GardenNotes.xcodeproj/project.pbxproj" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
content = path.read_text()
anchor = "remoteInfo = GardenNotes;"
if content.count(anchor) < 1:
    raise SystemExit("missing transformed PBX residual fixture anchor")
path.write_text(content.replace(anchor, "remoteInfo = TemplateApp;", 1))
PY
  set +e
  swift "$root/tools/bootstrap-app.swift" audit \
    --root "$fixture" \
    --manifest "$fixture/Config/template-identity.json" \
    --module-name GardenNotes >"$output" 2>"$errors"
  status=$?
  set -e
  [[ $status -ne 0 ]] || {
    echo 'audit accepted a true TemplateApp PBX residual' >&2
    exit 1
  }
  rm -rf "$fixture"
  fixture=''

  new_safety_fixture whitespace-rerun
  whitespace_arguments=(
    --display-name '  Garden Notes  '
    --module-name 'GardenNotes'
    --app-slug 'garden-notes'
    --bundle-id 'com.yuto.GardenNotes'
  )
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "${whitespace_arguments[@]}"
  ) >"$output" 2>"$errors"; then
    echo "normalized display-name first run failed: $(<"$errors")" >&2
    exit 1
  fi
  python3 - "$fixture/Config/app-identity.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as source:
    identity = json.load(source)
if identity["displayName"] != "Garden Notes":
    raise SystemExit(f"display name was not normalized: {identity['displayName']!r}")
PY
  whitespace_status_before="$(git -C "$fixture" status --porcelain=v1)"
  whitespace_head_before="$(git -C "$fixture" rev-parse HEAD)"
  whitespace_digest_before="$(repository_content_digest "$fixture")"
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "${whitespace_arguments[@]}"
  ) >"$output" 2>"$errors"; then
    echo "normalized display-name second run failed: $(<"$errors")" >&2
    exit 1
  fi
  [[ "$(<"$output")" == '{"appSlug":"garden-notes","bundleId":"com.yuto.GardenNotes","moduleName":"GardenNotes","resultRecordPath":"Config/app-identity.json","status":"already-complete"}' ]] || {
    echo "normalized display-name second run emitted unexpected result: $(<"$output")" >&2
    exit 1
  }
  [[ "$whitespace_status_before" == "$(git -C "$fixture" status --porcelain=v1)" &&
     "$whitespace_head_before" == "$(git -C "$fixture" rev-parse HEAD)" &&
     "$whitespace_digest_before" == "$(repository_content_digest "$fixture")" ]] || {
    echo 'normalized display-name second run mutated the repository' >&2
    exit 1
  }
  rm -rf "$fixture"
  fixture=''

  new_safety_fixture quoted-display-name
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" \
      --display-name 'Garden "Q" Notes' \
      --module-name 'GardenQNotes' \
      --app-slug 'garden-q-notes' \
      --bundle-id 'com.yuto.GardenQNotes'
  ) >"$output" 2>"$errors"; then
    echo "quoted display-name bootstrap failed: $(<"$errors")" >&2
    exit 1
  fi
  expect_dedicated_simulator_names "$fixture" 'Garden "Q" Notes'
  rm -rf "$fixture"
  fixture=''

  new_safety_fixture source-substring
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" \
      --display-name 'TemplateApp Notes' \
      --module-name 'TemplateApplication' \
      --app-slug 'template-app-notes' \
      --bundle-id 'com.yuto.TemplateApplication'
  ) >"$output" 2>"$errors"; then
    echo "valid identity containing the source name failed: $(<"$errors")" >&2
    exit 1
  fi
  if ! swift "$root/tools/bootstrap-app.swift" audit \
    --root "$fixture" \
    --manifest "$fixture/Config/template-identity.json" \
    --module-name TemplateApplication >"$output" 2>"$errors"; then
    echo "audit rejected a valid identity containing the source name: $(<"$errors")" >&2
    exit 1
  fi
  printf '\nTemplateApp\n' >>"$fixture/docs/README.md"
  set +e
  swift "$root/tools/bootstrap-app.swift" audit \
    --root "$fixture" \
    --manifest "$fixture/Config/template-identity.json" \
    --module-name TemplateApplication >"$output" 2>"$errors"
  status=$?
  set -e
  [[ $status -ne 0 ]] || {
    echo 'audit accepted an independent TemplateApp residual token' >&2
    exit 1
  }
  rm -rf "$fixture"
  fixture=''

  new_safety_fixture second-run
  historical_before="$(historical_plan_digest "$fixture")"
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "${garden_notes_arguments[@]}"
  ) >"$output" 2>"$errors"; then
    echo "initial safety bootstrap failed: $(<"$errors")" >&2
    exit 1
  fi
  [[ "$historical_before" == "$(historical_plan_digest "$fixture")" ]] || {
    echo 'bootstrap changed one or more historical plan files' >&2
    exit 1
  }
  grep -Fqx '`TemplateApp` は最小の SwiftUI アプリ、Unit Test、UI Test と、全アプリ標準のアプリ内フィードバック（D-076）だけを持ちます。サンプル機能、ダミー課金、ダミーAPI、使われないサービス層は含めません。' "$fixture/specs/architecture.md" || {
    echo 'bootstrap removed the explicit source-provenance explanation' >&2
    exit 1
  }
  grep -Fqx '新しいアプリ用リポジトリでは、`TemplateApp`をFeature実装のまま残しません。共有bootstrapは、検証済みの入力と`Config/template-identity.json`を正本として、次のアプリ固有Identityだけを変換します。' "$fixture/specs/architecture.md" || {
    echo 'bootstrap removed the explicit Identity Bootstrap explanation' >&2
    exit 1
  }
  grep -Fqx '├── GardenNotes/' "$fixture/specs/architecture.md"
  grep -Fqx 'GardenNotes/' "$fixture/specs/architecture.md"
  expect_dedicated_simulator_names "$fixture" 'Garden Notes'

  if ! swift "$root/tools/bootstrap-app.swift" audit \
    --root "$fixture" \
    --manifest "$fixture/Config/template-identity.json" \
    --module-name GardenNotes >"$output" 2>"$errors"; then
    echo "audit rejected a valid transformed repository: $(<"$errors")" >&2
    exit 1
  fi

  # D-098: an app that moved to the Mac's shared pair still passes the audit of a later run; a declaration
  # that mixes a shared name with another device does not.
  cp "$fixture/Config/dedicated-simulators.json" "$output.simulators"
  ruby -rjson -e '
    path, ipad = ARGV
    value = JSON.parse(File.read(path))
    names = {"iphone" => "Shared iPhone 17 Pro", "ipad" => ipad}
    value.fetch("devices").each { |device| device["name"] = names.fetch(device.fetch("family")) }
    File.write(path, JSON.pretty_generate(value) + "\n")
  ' "$fixture/Config/dedicated-simulators.json" 'Shared iPad Pro 13-inch (M5)'
  if ! swift "$root/tools/bootstrap-app.swift" audit \
    --root "$fixture" \
    --manifest "$fixture/Config/template-identity.json" \
    --module-name GardenNotes >"$output" 2>"$errors"; then
    echo "audit rejected the shared Simulator declaration: $(<"$errors")" >&2
    exit 1
  fi
  ruby -rjson -e '
    path = ARGV.fetch(0)
    value = JSON.parse(File.read(path))
    value.fetch("devices").last["name"] = "Other iPad Pro 13-inch (M5)"
    File.write(path, JSON.pretty_generate(value) + "\n")
  ' "$fixture/Config/dedicated-simulators.json"
  if swift "$root/tools/bootstrap-app.swift" audit \
    --root "$fixture" \
    --manifest "$fixture/Config/template-identity.json" \
    --module-name GardenNotes >"$output" 2>"$errors"; then
    echo 'audit accepted a declaration that mixes a shared name with another device' >&2
    exit 1
  fi
  mv "$output.simulators" "$fixture/Config/dedicated-simulators.json"

  same_status_before="$(git -C "$fixture" status --porcelain=v1)"
  same_head_before="$(git -C "$fixture" rev-parse HEAD)"
  same_digest_before="$(repository_content_digest "$fixture")"
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "${garden_notes_arguments[@]}"
  ) >"$output" 2>"$errors"; then
    echo "same second run failed: $(<"$errors")" >&2
    exit 1
  fi
  expected_complete='{"appSlug":"garden-notes","bundleId":"com.yuto.GardenNotes","moduleName":"GardenNotes","resultRecordPath":"Config/app-identity.json","status":"already-complete"}'
  [[ "$(<"$output")" == "$expected_complete" ]] || {
    echo "same second run emitted unexpected result: $(<"$output")" >&2
    exit 1
  }
  [[ "$same_status_before" == "$(git -C "$fixture" status --porcelain=v1)" &&
     "$same_head_before" == "$(git -C "$fixture" rev-parse HEAD)" &&
     "$same_digest_before" == "$(repository_content_digest "$fixture")" ]] || {
    echo 'same second run mutated the transformed repository' >&2
    exit 1
  }

  expect_bootstrap_rejection_without_mutation 'conflicting second run' \
    --display-name 'Other Garden' \
    --module-name 'OtherGarden' \
    --app-slug 'other-garden' \
    --bundle-id 'com.yuto.OtherGarden'

  new_safety_fixture display-tamper
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "${garden_notes_arguments[@]}"
  ) >"$output" 2>"$errors"; then
    echo "display-name tamper setup failed: $(<"$errors")" >&2
    exit 1
  fi
  python3 - "$fixture/GardenNotes.xcodeproj/project.pbxproj" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
content = path.read_text()
expected = 'INFOPLIST_KEY_CFBundleDisplayName = "Garden Notes";'
if content.count(expected) != 1:
    raise SystemExit("unexpected display-name setting fixture")
path.write_text(content.replace(expected, 'INFOPLIST_KEY_CFBundleDisplayName = "Tampered";', 1))
PY
  expect_bootstrap_rejection_without_mutation 'tampered display-name setting on same second run' \
    "${garden_notes_arguments[@]}"

  new_safety_fixture display-delete
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "${garden_notes_arguments[@]}"
  ) >"$output" 2>"$errors"; then
    echo "display-name deletion setup failed: $(<"$errors")" >&2
    exit 1
  fi
  python3 - "$fixture/GardenNotes.xcodeproj/project.pbxproj" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
content = path.read_text()
expected = '\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = "Garden Notes";\n'
if content.count(expected) != 1:
    raise SystemExit("unexpected display-name setting fixture")
path.write_text(content.replace(expected, "", 1))
PY
  expect_bootstrap_rejection_without_mutation 'deleted display-name setting on same second run' \
    "${garden_notes_arguments[@]}"

  # #476: a Debug build that lost its development Bundle ID would replace the App Store app on a device.
  new_safety_fixture development-bundle-delete
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "${garden_notes_arguments[@]}"
  ) >"$output" 2>"$errors"; then
    echo "development Bundle ID deletion setup failed: $(<"$errors")" >&2
    exit 1
  fi
  python3 - "$fixture/GardenNotes.xcodeproj/project.pbxproj" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
content = path.read_text()
expected = 'PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotes.dev;'
if content.count(expected) != 1:
    raise SystemExit("unexpected development Bundle ID fixture")
path.write_text(content.replace(expected, 'PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotes;', 1))
PY
  expect_bootstrap_rejection_without_mutation 'development Bundle ID replaced by the App Store one on same second run' \
    "${garden_notes_arguments[@]}"

  new_safety_fixture audit-residual
  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" "${garden_notes_arguments[@]}"
  ) >"$output" 2>"$errors"; then
    echo "residual audit setup failed: $(<"$errors")" >&2
    exit 1
  fi
  security_backup="$(mktemp -t app-bootstrap-security-backup.XXXXXX)"
  cp "$fixture/docs/security.md" "$security_backup"
  python3 - "$fixture/docs/security.md" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
content = path.read_text()
app_store = "ios-template/garden-notes/app-store-connect/production/key-id"
cloudflare = "ios-template/garden-notes/cloudflare/production/api-token"
if content.count(app_store) != 1 or content.count(cloudflare) != 1:
    raise SystemExit("unexpected transformed security fixture")
path.write_text(content.replace(app_store, cloudflare))
PY
  set +e
  swift "$root/tools/bootstrap-app.swift" audit \
    --root "$fixture" \
    --manifest "$fixture/Config/template-identity.json" \
    --module-name GardenNotes >"$output" 2>"$errors"
  status=$?
  set -e
  [[ $status -ne 0 ]] || {
    echo 'audit accepted a transformed security service substitution at constant total' >&2
    exit 1
  }
  cp "$security_backup" "$fixture/docs/security.md"
  rm -f "$security_backup"
  python3 - "$fixture/docs/security.md" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
path.write_text(path.read_text().replace("garden-notes", "template-app", 1))
PY
  set +e
  swift "$root/tools/bootstrap-app.swift" audit \
    --root "$fixture" \
    --manifest "$fixture/Config/template-identity.json" \
    --module-name GardenNotes >"$output" 2>"$errors"
  status=$?
  set -e
  [[ $status -ne 0 ]] || {
    echo 'audit accepted a live source residual' >&2
    exit 1
  }
  expect_bootstrap_rejection_without_mutation 'same second run with a live residual' \
    "${garden_notes_arguments[@]}"

  verify_xcode_list_calls 9
  echo 'safety rerun tests passed'
  exit 0
fi

if [[ "$mode" == "transaction" ]]; then
  source_hash_before="$(source_tree_digest)"
  fixture="$(mktemp -d -t app-bootstrap-transaction.XXXXXX)"
  rm -rf "$fixture"
  git clone --no-local "$root" "$fixture" >/dev/null
  set_clone_default_for_detached_root "$fixture"
  git -C "$fixture" checkout -b codex/test-bootstrap >/dev/null
  cp "$root/tools/bootstrap-app.swift" "$fixture/tools/bootstrap-app.swift"
  if ! git -C "$fixture" diff --quiet -- tools/bootstrap-app.swift; then
    git -C "$fixture" add -- tools/bootstrap-app.swift
    git -C "$fixture" -c user.name='Bootstrap Test' -c user.email='bootstrap-test@example.invalid' \
      commit -m 'test: add transactional bootstrap helper' >/dev/null
  fi

  caller_head_before="$(git -C "$fixture" rev-parse HEAD)"
  caller_status_before="$(git -C "$fixture" status --porcelain=v1)"
  caller_tree_before="$(git -C "$fixture" ls-files -s | shasum | awk '{print $1}')"
  worktrees_before="$(git -C "$fixture" worktree list --porcelain)"

  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" \
      --display-name 'Garden Notes' \
      --module-name 'GardenNotes' \
      --app-slug 'garden-notes' \
      --bundle-id 'com.yuto.GardenNotes'
  ) >"$output" 2>"$errors"; then
    echo "transaction failed: $(<"$errors")" >&2
    exit 1
  fi

  [[ "$caller_head_before" == "$(git -C "$fixture" rev-parse HEAD)" ]] || {
    echo 'transaction changed caller HEAD' >&2
    exit 1
  }
  [[ -z "$caller_status_before" ]] || {
    echo 'transaction fixture was unexpectedly dirty before apply' >&2
    exit 1
  }
  [[ -n "$(git -C "$fixture" status --porcelain=v1)" ]] || {
    echo 'transaction left no reviewable changes' >&2
    exit 1
  }
  [[ -z "$(git -C "$fixture" diff --cached --name-only)" ]] || {
    echo 'transaction left changes staged' >&2
    exit 1
  }
  [[ -e "$fixture/GardenNotes/GardenNotesApp.swift" ]] || {
    echo 'transaction did not apply renamed app source' >&2
    exit 1
  }
  [[ -e "$fixture/Config/app-identity.json" ]] || {
    echo 'transaction did not apply app identity' >&2
    exit 1
  }
  [[ "$worktrees_before" == "$(git -C "$fixture" worktree list --porcelain)" ]] || {
    echo 'transaction left a temporary worktree registered' >&2
    exit 1
  }
  [[ "$source_hash_before" == "$(source_tree_digest)" ]] || {
    echo 'transaction changed the original test-runner repository' >&2
    exit 1
  }
  [[ "$caller_tree_before" == "$(git -C "$fixture" ls-files -s | shasum | awk '{print $1}')" ]] || {
    echo 'transaction changed the caller index' >&2
    exit 1
  }
  expected_applied='{"appSlug":"garden-notes","bundleId":"com.yuto.GardenNotes","moduleName":"GardenNotes","resultRecordPath":"Config/app-identity.json","status":"applied"}'
  [[ "$(<"$output")" == "$expected_applied" ]] || {
    echo "transaction emitted unexpected result: $(<"$output")" >&2
    exit 1
  }

  if ! (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" \
      --display-name 'Garden Notes' \
      --module-name 'GardenNotes' \
      --app-slug 'garden-notes' \
      --bundle-id 'com.yuto.GardenNotes'
  ) >"$output" 2>"$errors"; then
    echo "same-identity transaction failed: $(<"$errors")" >&2
    exit 1
  fi
  expected_complete='{"appSlug":"garden-notes","bundleId":"com.yuto.GardenNotes","moduleName":"GardenNotes","resultRecordPath":"Config/app-identity.json","status":"already-complete"}'
  [[ "$(<"$output")" == "$expected_complete" ]] || {
    echo "same-identity transaction emitted unexpected result: $(<"$output")" >&2
    exit 1
  }

  verify_xcode_list_calls 1
  echo 'transaction tests passed'
  exit 0
fi

if [[ "$mode" == "trunk-default" ]]; then
  fixture="$(mktemp -d -t app-bootstrap-trunk.XXXXXX)"
  rm -rf "$fixture"
  git clone --no-local "$root" "$fixture" >/dev/null
  set_clone_default_for_detached_root "$fixture"
  git -C "$fixture" branch trunk
  git -C "$fixture" update-ref refs/remotes/origin/trunk "$(git -C "$fixture" rev-parse HEAD)"
  git -C "$fixture" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
  git -C "$fixture" checkout trunk >/dev/null

  set +e
  (
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" \
      --display-name 'Garden Notes' \
      --module-name 'GardenNotes' \
      --app-slug 'garden-notes' \
      --bundle-id 'com.yuto.GardenNotes'
  ) >"$output" 2>"$errors"
  status=$?
  set -e
  [[ $status -ne 0 ]] || {
    echo 'bootstrap allowed the caller default branch trunk' >&2
    exit 1
  }
  grep -Fq 'default branch' "$errors" || {
    echo "trunk rejection did not identify the default branch: $(<"$errors")" >&2
    exit 1
  }

  verify_xcode_list_calls 0
  echo 'trunk default tests passed'
  exit 0
fi

if [[ "$mode" == "cleanup-failure" ]]; then
  fixture="$(mktemp -d -t app-bootstrap-cleanup.XXXXXX)"
  rm -rf "$fixture"
  git clone --no-local "$root" "$fixture" >/dev/null
  set_clone_default_for_detached_root "$fixture"
  git -C "$fixture" checkout -b codex/test-bootstrap >/dev/null

  set +e
  (
    export BOOTSTRAP_TEST_REAL_GIT="$(command -v git)"
    export PATH="$root/tools/tests/fixtures/fail-worktree-remove:$PATH"
    cd "$fixture"
    "$root/tools/bootstrap-app.sh" \
      --display-name 'Garden Notes' \
      --module-name 'GardenNotes' \
      --app-slug 'garden-notes' \
      --bundle-id 'com.yuto.GardenNotes'
  ) >"$output" 2>"$errors"
  status=$?
  set -e
  [[ $status -ne 0 ]] || {
    echo 'bootstrap unexpectedly succeeded after worktree removal failed' >&2
    exit 1
  }
  retained_path="$(sed -n 's/^bootstrap-app: cleanup failed; staging worktree retained: //p' "$errors")"
  [[ ( "$retained_path" == /tmp/ios-template-bootstrap.*/worktree || "$retained_path" == /private/tmp/ios-template-bootstrap.*/worktree ) && -d "$retained_path" ]] || {
    echo "cleanup did not retain the exact staging worktree: $(<"$errors")" >&2
    exit 1
  }
  git -C "$fixture" worktree list --porcelain | grep -Fqx "worktree $retained_path" || {
    echo "cleanup removed the retained worktree registration: $(<"$errors")" >&2
    exit 1
  }
  git -C "$fixture" worktree remove --force "$retained_path"
  rm -rf -- "${retained_path%/worktree}"

  verify_xcode_list_calls 1
  echo 'cleanup failure tests passed'
  exit 0
fi

if [[ "$mode" == "transform" ]]; then
  source_hash_before="$(fixture_hash)"
  fixture="$(mktemp -d -t app-bootstrap-transform.XXXXXX)"
  rm -rf "$fixture"
  git clone --no-local "$root" "$fixture" >/dev/null
  set_clone_default_for_detached_root "$fixture"
  git -C "$fixture" checkout -b codex/test-bootstrap >/dev/null
  cp "$root/docs/README.md" "$fixture/docs/README.md"
  cp "$root/Config/ownership.yml" "$fixture/Config/ownership.yml"
  cp "$root/tools/tests/test-app-bootstrap.sh" "$fixture/tools/tests/test-app-bootstrap.sh"
  cp "$root/tools/tests/test-foundation.sh" "$fixture/tools/tests/test-foundation.sh"
  cp "$root/tools/tests/test-tracked-credential-scan.sh" "$fixture/tools/tests/test-tracked-credential-scan.sh"
  git -C "$fixture" add -- tools/tests/test-tracked-credential-scan.sh
  cp "$root/tools/tests/test-app-icon-workflow.sh" "$fixture/tools/tests/test-app-icon-workflow.sh"
  cp "$root/tools/install-app-icon.sh" "$fixture/tools/install-app-icon.sh"
  cp "$root/tools/validate-app-icon.sh" "$fixture/tools/validate-app-icon.sh"
  cp "$root/tools/inspect-app-icon.swift" "$fixture/tools/inspect-app-icon.swift"
  cp "$root/tools/tests/test-issue-contract.sh" "$fixture/tools/tests/test-issue-contract.sh"
  cp "$root/tools/tests/test-provider-preflight.sh" "$fixture/tools/tests/test-provider-preflight.sh"
  cp "$root/tools/tests/test-ui-direction-skill.sh" "$fixture/tools/tests/test-ui-direction-skill.sh"
  cp "$root/tools/lib/issue-contract.rb" "$fixture/tools/lib/issue-contract.rb"
  cp "$root/.agents/skills/app-bootstrap/SKILL.md" "$fixture/.agents/skills/app-bootstrap/SKILL.md"
  ui_direction_fixture_files=(
    AGENTS.md
    .github/ISSUE_TEMPLATE/feature.yml
    .agents/skills/plan-issue-batch/SKILL.md
    .agents/skills/ship-issue/SKILL.md
    .agents/skills/ship-issue-batch/SKILL.md
    specs/product.md
    specs/development-stages.md
    specs/acceptance.md
    specs/architecture.md
    specs/decisions.md
    docs/workflow.md
    docs/verification.md
    docs/references.md
    docs/agent-contracts/review-packet.md
    docs/agent-contracts/spec-reviewer.md
    docs/agent-contracts/ios-reviewer.md
    docs/agent-contracts/visual-reviewer.md
    docs/agent-contracts/acceptance-auditor.md
  )
  for path in "${ui_direction_fixture_files[@]}"; do
    cp "$root/$path" "$fixture/$path"
  done
  mkdir -p "$fixture/.agents/skills/ui-direction"
  cp "$root/.agents/skills/ui-direction/SKILL.md" "$fixture/.agents/skills/ui-direction/SKILL.md"
  rm -f "$fixture/.claude/skills/ui-direction"
  ln -s ../../.agents/skills/ui-direction "$fixture/.claude/skills/ui-direction"
  mkdir -p "$fixture/.agents/skills/app-icon"
  cp "$root/.agents/skills/app-icon/SKILL.md" "$fixture/.agents/skills/app-icon/SKILL.md"
  rm -f "$fixture/.claude/skills/app-icon"
  ln -s ../../.agents/skills/app-icon "$fixture/.claude/skills/app-icon"
  mkdir -p "$fixture/.agents/skills/ios-system-experiences/templates"
  cp "$root/.agents/skills/ios-system-experiences/SKILL.md" "$fixture/.agents/skills/ios-system-experiences/SKILL.md"
  cp "$root/.agents/skills/ios-system-experiences/templates/system-experiences-plan.md" "$fixture/.agents/skills/ios-system-experiences/templates/system-experiences-plan.md"
  rm -f "$fixture/.claude/skills/ios-system-experiences"
  ln -s ../../.agents/skills/ios-system-experiences "$fixture/.claude/skills/ios-system-experiences"
  mkdir -p "$fixture/.agents/skills/ios-design-3d-asset"
  cp "$root/.agents/skills/ios-design-3d-asset/SKILL.md" "$fixture/.agents/skills/ios-design-3d-asset/SKILL.md"
  rm -f "$fixture/.claude/skills/ios-design-3d-asset"
  ln -s ../../.agents/skills/ios-design-3d-asset "$fixture/.claude/skills/ios-design-3d-asset"
  ui_direction_skill_hash_before="$(shasum "$fixture/.agents/skills/ui-direction/SKILL.md" | awk '{print $1}')"
  app_icon_skill_hash_before="$(shasum "$fixture/.agents/skills/app-icon/SKILL.md" | awk '{print $1}')"
  ios_system_experiences_skill_hash_before="$(shasum "$fixture/.agents/skills/ios-system-experiences/SKILL.md" | awk '{print $1}')"
  ios_system_experiences_template_hash_before="$(shasum "$fixture/.agents/skills/ios-system-experiences/templates/system-experiences-plan.md" | awk '{print $1}')"
  ios_3d_skill_hash_before="$(shasum "$fixture/.agents/skills/ios-design-3d-asset/SKILL.md" | awk '{print $1}')"
  app_bootstrap_test_hash_before="$(shasum "$fixture/tools/tests/test-app-bootstrap.sh" | awk '{print $1}')"
  foundation_test_hash_before="$(shasum "$fixture/tools/tests/test-foundation.sh" | awk '{print $1}')"
  credential_scan_hash_before="$(shasum "$fixture/tools/tests/test-tracked-credential-scan.sh" | awk '{print $1}')"
  issue_contract_hash_before="$(shasum "$fixture/tools/lib/issue-contract.rb" | awk '{print $1}')"
  issue_contract_test_hash_before="$(shasum "$fixture/tools/tests/test-issue-contract.sh" | awk '{print $1}')"
  ui_direction_test_hash_before="$(shasum "$fixture/tools/tests/test-ui-direction-skill.sh" | awk '{print $1}')"
  ui_direction_symlink_before="$(readlink "$fixture/.claude/skills/ui-direction")"
  app_icon_symlink_before="$(readlink "$fixture/.claude/skills/app-icon")"
  ios_system_experiences_symlink_before="$(readlink "$fixture/.claude/skills/ios-system-experiences")"
  ios_3d_symlink_before="$(readlink "$fixture/.claude/skills/ios-design-3d-asset")"
  historical_plan="$fixture/docs/superpowers/plans/2026-08-22-app-bootstrap.md"
  # #356: docs/superpowers/ is template-only (tools/template-sync/ownership.json), so an app that adopted the
  # template (it records Config/template-base.json, D-074) has no historical plan to protect. The template
  # always reads its plan, and a missing plan still fails there.
  historical_plan_hash_before=''
  if [[ ! -f "$fixture/Config/template-base.json" || -e "$historical_plan" ]]; then
    historical_plan_hash_before="$(shasum "$historical_plan" | awk '{print $1}')"
  fi
  pbx_uuid_hash_before="$(rg -o '[A-F0-9]{24}' "$fixture/TemplateApp.xcodeproj/project.pbxproj" | LC_ALL=C sort -u | shasum | awk '{print $1}')"

  if ! swift "$bootstrap" apply \
    --root "$fixture" \
    --manifest "$fixture/$manifest" \
    --display-name 'Garden Notes' \
    --module-name 'GardenNotes' \
    --app-slug 'garden-notes' \
    --bundle-id 'com.yuto.GardenNotes' >"$output" 2>"$errors"; then
    echo "transform failed: $(<"$errors")" >&2
    exit 1
  fi

  for expected_path in \
    GardenNotes.xcodeproj \
    GardenNotes.xcodeproj/xcshareddata/xcschemes/GardenNotes.xcscheme \
    GardenNotes/GardenNotesApp.swift \
    GardenNotesTests/GardenNotesTests.swift \
    GardenNotesUITests/GardenNotesUITests.swift; do
    [[ -e "$fixture/$expected_path" ]] || {
      echo "missing transformed path: $expected_path" >&2
      exit 1
    }
  done

  # In-app feedback (D-076) moves with the app and keeps no source identifier.
  for feedback_path in \
    GardenNotes/Features/Feedback/FeedbackClient.swift \
    GardenNotes/Features/Feedback/FeedbackEndpoint.json \
    GardenNotes/Features/Feedback/FeedbackSubmission.swift \
    GardenNotes/Features/Feedback/FeedbackView.swift \
    GardenNotes/PrivacyInfo.xcprivacy \
    GardenNotesUITests/FeedbackUITests.swift; do
    [[ -f "$fixture/$feedback_path" ]] || { echo "missing feedback path after bootstrap: $feedback_path" >&2; exit 1; }
    if grep -Eq 'TemplateApp|template-app|template\.welcome' "$fixture/$feedback_path"; then
      echo "feedback file keeps a source identifier after bootstrap: $feedback_path" >&2
      exit 1
    fi
  done

  pbxproj="$fixture/GardenNotes.xcodeproj/project.pbxproj"
  grep -Fq 'PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotes;' "$pbxproj"
  grep -Fq 'PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotesTests;' "$pbxproj"
  grep -Fq 'PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotesUITests;' "$pbxproj"
  grep -Fq 'DEVELOPMENT_TEAM = AUZ2MV247A;' "$pbxproj"
  python3 - "$pbxproj" <<'PY'
import sys

with open(sys.argv[1]) as source:
    content = source.read()

def configuration(name):
    marker = f"/* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;"
    blocks = [block.split("\t\t\tname = ", 1)[0] for block in content.split(marker)[1:]]
    blocks = [block for block in blocks if "PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotes" in block
              and "PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotesTests" not in block
              and "PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotesUITests" not in block]
    if len(blocks) != 1:
        raise SystemExit(f"expected exactly one App {name} configuration, found {len(blocks)}")
    return blocks[0]

# #476: Debug installs beside the App Store app; Release keeps the App Store identity.
expected = {
    "Debug": ('PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotes.dev;', 'INFOPLIST_KEY_CFBundleDisplayName = "Garden Notes Dev";'),
    "Release": ('PRODUCT_BUNDLE_IDENTIFIER = com.yuto.GardenNotes;', 'INFOPLIST_KEY_CFBundleDisplayName = "Garden Notes";'),
}
for name, settings in expected.items():
    block = configuration(name)
    for setting in settings:
        if block.count(setting) != 1:
            raise SystemExit(f"{name} configuration is missing {setting}")
    if block.count("PRODUCT_BUNDLE_IDENTIFIER = ") != 1 or block.count("INFOPLIST_KEY_CFBundleDisplayName = ") != 1:
        raise SystemExit(f"{name} configuration has more than one App identity setting")
for setting in [setting for settings in expected.values() for setting in settings]:
    if content.count(setting) != 1:
        raise SystemExit(f"expected exactly one {setting}, found {content.count(setting)}")
if "TemplateApp Dev" in content or "TemplateApp.dev" in content:
    raise SystemExit("the template's development identity remains after bootstrap")
PY
  [[ "$pbx_uuid_hash_before" == "$(rg -o '[A-F0-9]{24}' "$pbxproj" | LC_ALL=C sort -u | shasum | awk '{print $1}')" ]] || {
    echo 'PBX UUIDs changed during transform' >&2
    exit 1
  }
  grep -Fqx '@testable import GardenNotes' "$fixture/GardenNotesTests/GardenNotesTests.swift"
  grep -Fqx 'struct GardenNotesApp: App {' "$fixture/GardenNotes/GardenNotesApp.swift"
  grep -Fqx '            Text("garden-notes.welcome")' "$fixture/GardenNotes/ContentView.swift"
  grep -Fqx '                .accessibilityIdentifier("garden-notes.welcome-title")' "$fixture/GardenNotes/ContentView.swift"
  grep -Fqx 'ios-template/garden-notes/elevenlabs/production/api-key' "$fixture/docs/security.md"
  grep -Fqx '~/Library/Application Support/iOS-Template/secrets/${appSlug}/' "$fixture/docs/security.md"
  grep -Fqx '  "file": "GardenNotes/Settings/NotificationSettings.swift",' "$fixture/docs/agent-contracts/review-packet.md"
  python3 - "$fixture" <<'PY'
from pathlib import Path
import sys

root = Path(sys.argv[1])
architecture = (root / "specs/architecture.md").read_text()
verification = (root / "docs/verification.md").read_text()
review_packet = (root / "docs/agent-contracts/review-packet.md").read_text()
if architecture.count("TemplateApp") != 3:
    raise SystemExit("transformed architecture did not retain exactly three template identifiers")
if architecture.count("`TemplateApp`とIdentity bootstrap直後の派生アプリに") != 1:
    raise SystemExit("transformed architecture lost the template AdMob boundary")
for label, content in (("verification", verification), ("review packet", review_packet)):
    if content.count("fixture成功をGardenNotes統合") != 1:
        raise SystemExit(f"{label} did not transform the fixture identity exactly once")
    if "fixture成功をTemplateApp統合" in content:
        raise SystemExit(f"{label} retained a source fixture identity")
PY
  grep -Fqx '# Garden Notes agent contract' "$fixture/AGENTS.md" || {
    echo 'AGENTS heading was not transformed with the display name' >&2
    exit 1
  }
  [[ "$ui_direction_skill_hash_before" == "$(shasum "$fixture/.agents/skills/ui-direction/SKILL.md" | awk '{print $1}')" ]] || {
    echo 'UI direction skill changed during transform' >&2
    exit 1
  }
  [[ "$app_bootstrap_test_hash_before" == "$(shasum "$fixture/tools/tests/test-app-bootstrap.sh" | awk '{print $1}')" ]] || {
    echo 'app bootstrap policy test changed during transform' >&2
    exit 1
  }
  [[ "$foundation_test_hash_before" == "$(shasum "$fixture/tools/tests/test-foundation.sh" | awk '{print $1}')" && -x "$fixture/tools/tests/test-foundation.sh" ]] || {
    echo 'foundation policy test changed or lost its executable bit during transform' >&2
    exit 1
  }
  [[ "$credential_scan_hash_before" == "$(shasum "$fixture/tools/tests/test-tracked-credential-scan.sh" | awk '{print $1}')" && -x "$fixture/tools/tests/test-tracked-credential-scan.sh" ]] || {
    echo 'credential scan changed or lost its executable bit during transform' >&2
    exit 1
  }
  [[ "$issue_contract_hash_before" == "$(shasum "$fixture/tools/lib/issue-contract.rb" | awk '{print $1}')" ]] || {
    echo 'Issue-contract route parser changed during transform' >&2
    exit 1
  }
  [[ "$issue_contract_test_hash_before" == "$(shasum "$fixture/tools/tests/test-issue-contract.sh" | awk '{print $1}')" && -x "$fixture/tools/tests/test-issue-contract.sh" ]] || {
    echo 'Issue-contract route tests changed or lost their executable bit during transform' >&2
    exit 1
  }
  [[ "$ui_direction_test_hash_before" == "$(shasum "$fixture/tools/tests/test-ui-direction-skill.sh" | awk '{print $1}')" ]] || {
    echo 'UI direction policy test changed during transform' >&2
    exit 1
  }
  [[ -x "$fixture/tools/tests/test-ui-direction-skill.sh" ]] || {
    echo 'UI direction policy test lost its executable bit during transform' >&2
    exit 1
  }
  [[ -L "$fixture/.claude/skills/ui-direction" && "$ui_direction_symlink_before" == "$(readlink "$fixture/.claude/skills/ui-direction")" && -f "$fixture/.claude/skills/ui-direction/SKILL.md" ]] || {
    echo 'portable Claude UI direction skill link changed during transform' >&2
    exit 1
  }
  [[ "$app_icon_skill_hash_before" == "$(shasum "$fixture/.agents/skills/app-icon/SKILL.md" | awk '{print $1}')" ]] || {
    echo 'App icon skill changed during transform' >&2
    exit 1
  }
  [[ -L "$fixture/.claude/skills/app-icon" && "$app_icon_symlink_before" == "$(readlink "$fixture/.claude/skills/app-icon")" && -f "$fixture/.claude/skills/app-icon/SKILL.md" ]] || {
    echo 'portable Claude App icon skill link changed during transform' >&2
    exit 1
  }
  [[ "$ios_system_experiences_skill_hash_before" == "$(shasum "$fixture/.agents/skills/ios-system-experiences/SKILL.md" | awk '{print $1}')" ]] || {
    echo 'iOS system experiences skill changed during transform' >&2
    exit 1
  }
  [[ "$ios_system_experiences_template_hash_before" == "$(shasum "$fixture/.agents/skills/ios-system-experiences/templates/system-experiences-plan.md" | awk '{print $1}')" ]] || {
    echo 'iOS system experiences template changed during transform' >&2
    exit 1
  }
  [[ -L "$fixture/.claude/skills/ios-system-experiences" && "$ios_system_experiences_symlink_before" == "$(readlink "$fixture/.claude/skills/ios-system-experiences")" && -f "$fixture/.claude/skills/ios-system-experiences/SKILL.md" ]] || {
    echo 'portable Claude iOS system experiences skill link changed during transform' >&2
    exit 1
  }
  [[ "$ios_3d_skill_hash_before" == "$(shasum "$fixture/.agents/skills/ios-design-3d-asset/SKILL.md" | awk '{print $1}')" ]] || {
    echo 'iOS 3D assets skill changed during transform' >&2
    exit 1
  }
  [[ -L "$fixture/.claude/skills/ios-design-3d-asset" && "$ios_3d_symlink_before" == "$(readlink "$fixture/.claude/skills/ios-design-3d-asset")" && -f "$fixture/.claude/skills/ios-design-3d-asset/SKILL.md" ]] || {
    echo 'portable Claude iOS 3D assets skill link changed during transform' >&2
    exit 1
  }
  for executable in tools/install-app-icon.sh tools/validate-app-icon.sh tools/tests/test-app-icon-workflow.sh; do
    [[ -x "$fixture/$executable" ]] || { echo "App icon executable lost its mode: $executable" >&2; exit 1; }
  done

  python3 - "$fixture" <<'PY'
from pathlib import Path
import sys

root = Path(sys.argv[1])
contracts = {
    "AGENTS.md": (
        ".agents/skills/app-icon/SKILL.md",
        ".agents/skills/ios-system-experiences/SKILL.md",
        ".agents/skills/ios-design-3d-asset/SKILL.md",
        "`gpt-6.3-astra`",
        ".agents/skills/ui-direction/SKILL.md",
        "UI-direction route: <route>; Scope: <nonempty>; Reason: <nonempty>",
        "prefix外のroute語は数えない",
        "UI Issueの3 field `UI verification`はlive guidance",
        "現在Head",
    ),
    "docs/README.md": (
        "### App icon",
        "System Experiences Planning Gate",
        ".agents/skills/app-icon/SKILL.md",
        ".agents/skills/ios-design-3d-asset/SKILL.md",
        "tools/install-app-icon.sh",
        ".agents/skills/ui-direction/SKILL.md",
        "2〜3個の自己完結HTML案",
        "WKWebView実装",
    ),
    "specs/product.md": (
        "### 3.2 アプリアイコン",
        "System Experiences Planning Gate",
        "### 5.1 3Dモデル制作方針",
        "`gpt-6.3-astra`",
        "exactly 2案",
        "development-stages.md#11-適用判定",
        "Gateに依存するUI Issue",
        "依存しない非UI Issue",
    ),
    "specs/development-stages.md": (
        "### 1.1 適用判定",
        "System Experiences Planning Issue",
        ".artifacts/ui-direction/<flow-slug>/<revision>/comparison.html",
        "exact SHA-256",
        "専用Issue、Branch、PRでマージ",
        "`WKWebView`",
        "現在Head",
    ),
    "specs/acceptance.md": (
        "tools/validate-app-icon.sh",
        "System Experiences Planning Gate",
        "3D asset authoring",
        "`gpt-6.3-astra`",
        "stable concept ID",
        "UI Direction Gateの適用判定",
        "immutable revisionとexact SHA-256",
        "アプリ固有の確定specと追記型Decision",
        "HTML比較をnative iOS証拠として代用しない",
    ),
    "specs/architecture.md": (
        "### 2.2 App Icon境界",
        "System Experiences設計境界",
        "`ios-design-3d-asset`",
        "Config/app-icon.json",
        "### 4.1 UI Direction成果物の境界",
        "Content Security Policy",
        "新しいIssue-contract field",
        "HTML用canonical evidence schema",
    ),
    "specs/decisions.md": (
        "## D-031: Identity確定後にシンプルな画像生成アプリアイコンを必須化する",
        "## D-051: 全アプリでSystem Experiencesの評価を必須化する",
        "Related Issue: #49",
        "## D-032: 3D asset authoringをCodex GPT-6 Astraへ固定する",
        "Related Issue: #51",
        "## D-030: 方向未確定の主要UIに条件付きHTML比較を導入する",
        "追記型Decision",
        "Related Issue: #47",
    ),
    "docs/workflow.md": (
        "### 2.2 App Icon Gate",
        "System Experiences Planning Gate",
        "### 2.3 3D authoring route",
        "`gpt-6.3-astra`",
        "../.agents/skills/app-icon/SKILL.md",
        "### 2.1 shape前のUI Direction Gate",
        ".artifacts/ui-direction/<flow-slug>/<revision>/comparison.html",
        "blocked:dependency",
        "新しいmutable contract fieldは追加しません",
    ),
    "docs/verification.md": (
        "tools/validate-app-icon.sh",
        "3D asset authoring",
        "`gpt-6.3-astra`",
        "default AppIcon entry",
        "../.agents/skills/ui-direction/SKILL.md",
        "decision-support artifact",
        "current-Head Build／Test／Simulator",
        "HTMLのDOMやCSSではなく",
    ),
    ".github/ISSUE_TEMPLATE/feature.yml": (
        ".agents/skills/ui-direction/SKILL.md",
        "direction-selection specification Issue",
        "`Not applicable`",
    ),
    ".agents/skills/app-bootstrap/SKILL.md": (
        "../app-icon/SKILL.md",
        "../ios-system-experiences/SKILL.md",
        "dependent App Icon Issue",
        "../ui-direction/SKILL.md",
        "treat Identity bootstrap itself as non-UI work",
        "authoritative declaration to be sealed",
        "2026-09-06T00:31:41Z",
        "Ambiguity fails closed into the gate",
    ),
    ".agents/skills/ios-design-3d-asset/SKILL.md": (
        "## Authoring routes (D-082)",
        "reasoning effort `xhigh`",
        "RealityKit",
    ),
    ".agents/skills/plan-issue-batch/SKILL.md": (
        "../ui-direction/SKILL.md",
        "../ios-system-experiences/SKILL.md",
        "separate specification/Decision Issue",
        "may continue independently",
    ),
    ".agents/skills/ship-issue/SKILL.md": (
        "../ui-direction/SKILL.md",
        "System Experiences Planning Issue",
        "packet-sealed AC-text prefix",
        "never ship the comparison HTML",
    ),
    ".agents/skills/ship-issue-batch/SKILL.md": (
        "../ui-direction/SKILL.md",
        "../ios-system-experiences/SKILL.md",
        "dependency is `done`",
        "bounded direction-neutral UI",
        "Ambiguity gates",
    ),
    "docs/agent-contracts/spec-reviewer.md": (
        "../../.agents/skills/ui-direction/SKILL.md",
        "merged confirmed selection record",
        "Comparison HTML alone is not approval or a specification anchor",
    ),
    "docs/agent-contracts/review-packet.md": (
        "liveな`UI verification`本文はIssue contractにもreview packetにも含めません",
        "2026-09-06T00:31:41Z",
        "earlier contract has one or more candidates",
        "malformed, unknown-route, empty Scope/Reason, and multiple-candidate cases are not legacy",
        "packet-bound Issue contract's Goal, Acceptance criteria, Spec anchors, Dependencies, linked confirmed spec/Decision, current-Head diff, and evidence",
    ),
    "docs/agent-contracts/ios-reviewer.md": (
        "../../.agents/skills/ui-direction/SKILL.md",
        "current-Head native Build/Test/Simulator evidence",
        "Never rely on live UI verification",
        "not-applicable Identity/bootstrap or pure non-UI work",
    ),
    "docs/agent-contracts/visual-reviewer.md": (
        "../../.agents/skills/ui-direction/SKILL.md",
        "CSS-pixel parity",
        "HTML comparison as native evidence",
    ),
    "docs/agent-contracts/acceptance-auditor.md": (
        "../../.agents/skills/ui-direction/SKILL.md",
        "review packet does not contain live UI verification",
        "packet-sealed Goal",
        "current-Head native implementation evidence",
    ),
}

# #356: specs/product.md belongs to the app (tools/template-sync/ownership.json). An app that adopted the
# template (it records Config/template-base.json, D-074) keeps its own product specification, so the
# template's policy sections are checked there only in the template.
# #433: specs/acceptance.md belongs to the app as well.
if (root / "Config/template-base.json").is_file():
    del contracts["specs/product.md"]
    del contracts["specs/acceptance.md"]

missing = []
for relative, anchors in contracts.items():
    path = root / relative
    if not path.is_file():
        missing.append(f"{relative}: missing file")
        continue
    text = path.read_text()
    absent = [anchor for anchor in anchors if anchor not in text]
    if absent:
        missing.append(f"{relative}: {absent!r}")

if missing:
    raise SystemExit("bootstrap did not preserve the UI direction policy:\n" + "\n".join(missing))
PY

  python3 - "$fixture/Config/app-identity.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as source:
    actual = json.load(source)

expected = {
    "appSlug": "garden-notes",
    "bundleId": "com.yuto.GardenNotes",
    "displayName": "Garden Notes",
    "moduleName": "GardenNotes",
    "schemaVersion": 1,
    "sourceIdentityVersion": 1,
}
if actual != expected:
    raise SystemExit(f"unexpected app identity: {actual!r}")
PY

  python3 - "$fixture/Config/ownership.yml" <<'PY'
import sys

with open(sys.argv[1]) as source:
    actual = source.read()

expected = """schemaVersion: 2

github:
  login: yuto1201

supabase:
  organizationId: kmjpkzaqlewqnypyqwkg
  organizationName: "yuto1201's Org"
  projectRef: null

cloudflare:
  accountId: 7ea8e713d76506f9e303f58624829aa5
  accountName: Yuto Dev
  plan: free
  target: null

linear:
  workspaceSlug: yuto33004
  workspaceUrl: https://linear.app/yuto33004
  teamKey: YUT

vercel:
  teamId: team_ANEUn6gVL8dccPaY08wkvxFt
  teamSlug: yuto16
  plan: hobby
  projectId: null

elevenlabs:
  accountId: null
  workspaceId: null

appStore:
  teamId: AUZ2MV247A
  bundleId: com.yuto.GardenNotes
  apiKeyType: team-app-manager
"""
if actual != expected:
    raise SystemExit(f"unexpected ownership content: {actual!r}")
PY
  if ! (
    cd "$fixture"
    bash tools/tests/test-foundation.sh
  ) >"$output" 2>"$errors"; then
    echo "Foundation failed after disposable bootstrap: $(<"$errors")" >&2
    exit 1
  fi
  if ! (
    cd "$fixture"
    bash tools/tests/test-delivery-stages.sh
  ) >"$output" 2>"$errors"; then
    echo "Delivery-stage contracts failed after disposable bootstrap: $(<"$errors")" >&2
    exit 1
  fi
  if ! (
    cd "$fixture"
    bash tools/tests/test-ui-direction-skill.sh
  ) >"$output" 2>"$errors"; then
    echo "UI direction policy failed after disposable bootstrap: $(<"$errors")" >&2
    exit 1
  fi
  if ! (
    cd "$fixture"
    bash tools/tests/test-app-icon-workflow.sh
  ) >"$output" 2>"$errors"; then
    echo "App icon workflow failed after disposable bootstrap: $(<"$errors")" >&2
    exit 1
  fi
  if ! (
    cd "$fixture"
    bash tools/tests/test-issue-contract.sh
  ) >"$output" 2>"$errors"; then
    echo "Issue-contract route behavior failed after disposable bootstrap: $(<"$errors")" >&2
    exit 1
  fi
  if [[ -n "$historical_plan_hash_before" ]]; then
    [[ "$historical_plan_hash_before" == "$(shasum "$historical_plan" | awk '{print $1}')" ]] || {
      echo 'historical plan changed during transform' >&2
      exit 1
    }
  elif [[ -e "$historical_plan" ]]; then
    echo 'transform created a historical plan in an app that adopted the template' >&2
    exit 1
  fi

  xcode_list_parent="$(mktemp -d -t app-bootstrap-xcode-list.XXXXXX)"
  if ! bounded_run generated-sample-xcode-list "${IOS_TEMPLATE_BOOTSTRAP_XCODE_TIMEOUT_SECONDS:-300}" \
    /usr/bin/env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
    xcodebuild -list -json -project "$fixture/GardenNotes.xcodeproj" \
    "-IDEDerivedDataPathOverride=$xcode_list_parent/DerivedData" >"$output" 2>"$errors"; then
    echo "xcodebuild -list failed: $(<"$errors")" >&2
    exit 1
  fi
  rm -rf "$xcode_list_parent"
  xcode_list_parent=''
  python3 - "$output" <<'PY'
import json
import sys

with open(sys.argv[1]) as source:
    listing = json.load(source)

project = listing["project"]
if project["name"] != "GardenNotes":
    raise SystemExit(f"unexpected project: {project['name']!r}")
if project["schemes"] != ["GardenNotes"]:
    raise SystemExit(f"unexpected schemes: {project['schemes']!r}")
if project["targets"] != ["GardenNotes", "GardenNotesTests", "GardenNotesUITests"]:
    raise SystemExit(f"unexpected targets: {project['targets']!r}")
PY

  escaped_fixture="$(mktemp -d -t app-bootstrap-escaped.XXXXXX)"
  rm -rf "$escaped_fixture"
  git clone --no-local "$root" "$escaped_fixture" >/dev/null
  set_clone_default_for_detached_root "$escaped_fixture"
  git -C "$escaped_fixture" checkout -b codex/test-bootstrap-escaped >/dev/null
  escaped_display_name='Garden "Notes" \ Draft'
  if ! swift "$bootstrap" apply \
    --root "$escaped_fixture" \
    --manifest "$escaped_fixture/$manifest" \
    --display-name "$escaped_display_name" \
    --module-name 'QuotedGardenNotes' \
    --app-slug 'quoted-garden-notes' \
    --bundle-id 'com.yuto.QuotedGardenNotes' >"$output" 2>"$errors"; then
    echo "quoted display-name transform failed: $(<"$errors")" >&2
    exit 1
  fi
  python3 - "$escaped_fixture/QuotedGardenNotes.xcodeproj/project.pbxproj" <<'PY'
import sys

with open(sys.argv[1]) as source:
    content = source.read()

for display_name_setting in (
    r'INFOPLIST_KEY_CFBundleDisplayName = "Garden \"Notes\" \\ Draft";',
    r'INFOPLIST_KEY_CFBundleDisplayName = "Garden \"Notes\" \\ Draft Dev";',
):
    if content.count(display_name_setting) != 1:
        raise SystemExit(f"expected exactly one escaped display-name setting {display_name_setting}, found {content.count(display_name_setting)}")
PY
  xcode_list_parent="$(mktemp -d -t app-bootstrap-xcode-list.XXXXXX)"
  if ! bounded_run generated-sample-quoted-xcode-list "${IOS_TEMPLATE_BOOTSTRAP_XCODE_TIMEOUT_SECONDS:-300}" \
    /usr/bin/env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
    xcodebuild -list -json -project "$escaped_fixture/QuotedGardenNotes.xcodeproj" \
    "-IDEDerivedDataPathOverride=$xcode_list_parent/DerivedData" >"$output" 2>"$errors"; then
    echo "quoted display-name xcodebuild -list failed: $(<"$errors")" >&2
    exit 1
  fi
  rm -rf "$xcode_list_parent"
  xcode_list_parent=''
  [[ "$source_hash_before" == "$(fixture_hash)" ]] || {
    echo 'apply changed content outside its staging root' >&2
    exit 1
  }

  verify_xcode_list_calls 2
  echo 'transform tests passed'
  exit 0
fi

expect_valid

display_30='123456789012345678901234567890'
display_31='1234567890123456789012345678901'
module_50="$(printf 'M%.0s' {1..50})"
module_51="${module_50}M"
slug_50="$(printf 'a%.0s' {1..50})"
slug_51="${slug_50}a"

expect_valid_case 'display name at 30 characters' \
  --display-name "$display_30" --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_valid_case 'display name with quotes and backslash' \
  --display-name 'Garden "Notes" \ Draft' --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'display name at 31 characters' \
  --display-name "$display_31" --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_valid_case 'module name at 50 characters' \
  --display-name 'Garden Notes' --module-name "$module_50" --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'module name at 51 characters' \
  --display-name 'Garden Notes' --module-name "$module_51" --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_valid_case 'app slug at 50 characters' \
  --display-name 'Garden Notes' --module-name 'GardenNotes' --app-slug "$slug_50" --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'app slug at 51 characters' \
  --display-name 'Garden Notes' --module-name 'GardenNotes' --app-slug "$slug_51" --bundle-id 'com.yuto.GardenNotes'
expect_valid_case 'bundle segment beginning with a digit' \
  --display-name 'Garden Notes' --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.3yuto.GardenNotes'
expect_valid_case 'target values may contain the source prefix without being no-ops' \
  --display-name 'TemplateApp Notes' --module-name 'TemplateApplication' --app-slug 'template-app-notes' --bundle-id 'com.yuto.TemplateApplication'

expect_invalid 'empty display name' \
  --display-name '' --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'display name equal to source identity' \
  --display-name 'TemplateApp' --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'display name containing slash' \
  --display-name 'Garden/Notes' --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'module beginning with a digit' \
  --display-name 'Garden Notes' --module-name '1GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'module name with one character' \
  --display-name 'Garden Notes' --module-name 'A' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'module name beginning with an underscore' \
  --display-name 'Garden Notes' --module-name '_Garden' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'module name containing an underscore' \
  --display-name 'Garden Notes' --module-name 'Garden_Notes' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'module containing whitespace' \
  --display-name 'Garden Notes' --module-name 'Garden Notes' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'module equal to TemplateApp' \
  --display-name 'Garden Notes' --module-name 'TemplateApp' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'Swift keyword as module' \
  --display-name 'Garden Notes' --module-name 'class' --app-slug 'garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'uppercase app slug' \
  --display-name 'Garden Notes' --module-name 'GardenNotes' --app-slug 'Garden-notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'slug with adjacent hyphens' \
  --display-name 'Garden Notes' --module-name 'GardenNotes' --app-slug 'garden--notes' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'app slug equal to source identity' \
  --display-name 'Garden Notes' --module-name 'GardenNotes' --app-slug 'template-app' --bundle-id 'com.yuto.GardenNotes'
expect_invalid 'bundle ID without a dot' \
  --display-name 'Garden Notes' --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'comyutoGardenNotes'
expect_invalid 'bundle segment beginning with a hyphen' \
  --display-name 'Garden Notes' --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.yuto.-GardenNotes'
expect_invalid 'Bundle ID equal to source identity' \
  --display-name 'Garden Notes' --module-name 'GardenNotes' --app-slug 'garden-notes' --bundle-id 'com.yuto.TemplateApp'

verify_xcode_list_calls 0
echo 'validation tests passed'
