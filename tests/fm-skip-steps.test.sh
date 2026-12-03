#!/usr/bin/env bash
# Step-skip behavior for a skip=<csv> project, whose worker runs the pipeline
# with those steps skipped and lands by fast-forward (bin/fm-project-mode.sh
# owns the registry token, bin/fm-dod-lib.sh the contract). These drive the real spawn path with a fake terminal: the task
# spawn launches only when the brief and the registry agree on the skip list.
set -u

# shellcheck source=tests/fixtures.sh
. "$(dirname "${BASH_SOURCE[0]}")/fixtures.sh"

BRIEF="$ROOT/bin/fm-brief.sh"
TMP_ROOT=$(fm_test_tmproot fm-skip-steps)

# make_case <name> <id> <registry-tokens> [<brief-flags>...]: a home whose
# registry holds the tokens, a project with a pooled worktree, and a brief
# scaffolded with the flags. Sets CASE_DIR, HOME_DIR, PROJECT_DIR, POOL_DIR,
# FAKEBIN_DIR.
make_case() {
  local name=$1 id=$2 tokens=$3 content
  shift 3
  CASE_DIR="$TMP_ROOT/$name"
  HOME_DIR="$CASE_DIR/home"
  PROJECT_DIR="$CASE_DIR/project"
  POOL_DIR="$CASE_DIR/pool"
  FAKEBIN_DIR=$(make_spawn_fakebin "$CASE_DIR/fake")
  mkdir -p "$HOME_DIR/data" "$HOME_DIR/projects" "$HOME_DIR/state" "$HOME_DIR/config"
  printf 'codex\n' > "$HOME_DIR/config/crew-harness"
  printf -- '- project [%s] - fixture (added 2026-01-01)\n' "$tokens" > "$HOME_DIR/data/projects.md"
  touch "$HOME_DIR/state/.last-watcher-beat"
  git init --quiet -b main "$PROJECT_DIR"
  printf 'base\n' > "$PROJECT_DIR/README.md"
  git -C "$PROJECT_DIR" add README.md
  git -C "$PROJECT_DIR" -c user.name='Firstmate Tests' -c user.email='tests@example.invalid' commit -qm initial
  git -C "$PROJECT_DIR" worktree add --quiet --detach "$POOL_DIR" "$(git -C "$PROJECT_DIR" rev-parse HEAD)"
  FM_HOME="$HOME_DIR" "$BRIEF" "$id" project --mode no-mistakes "$@" >/dev/null \
    || fail "the brief for $id should scaffold"
  content=$(cat "$HOME_DIR/data/$id/brief.md")
  content=${content//'{TASK}'/Write the PR text by hand.}
  content=${content//'{FIRSTMATE_SPEC}'/Exercise the spawn path.}
  printf '%s\n' "$content" > "$HOME_DIR/data/$id/brief.md"
}

run_spawn() {  # <id> <args...>
  local id=$1
  shift
  fm_test_run_spawn "$HOME_DIR" "$POOL_DIR" "$FAKEBIN_DIR" "$id" "$PROJECT_DIR" "$@"
}

PM="$ROOT/bin/fm-project-mode.sh"

test_registry_skip_output_and_refusals() {
  local out
  make_case reg skip-r1 "no-mistakes skip=pr,ci"
  out=$(FM_HOME="$HOME_DIR" "$PM" --skip project) || fail "skip=pr,ci should resolve"
  [ "$out" = "pr,ci" ] || fail "expected pr,ci, got: $out"
  make_case none skip-r2 "no-mistakes"
  out=$(FM_HOME="$HOME_DIR" "$PM" --skip project) || fail "no token should resolve"
  [ "$out" = none ] || fail "expected none, got: $out"
  make_case bad1 skip-r3 "no-mistakes skip=ci"
  FM_HOME="$HOME_DIR" "$PM" --skip project >/dev/null 2>&1 && fail "skip=ci without pr launched"
  make_case bad2 skip-r4 "no-mistakes skip=push"
  FM_HOME="$HOME_DIR" "$PM" --skip project >/dev/null 2>&1 && fail "skip=push was accepted"
  make_case bad3 skip-r5 "direct-PR skip=pr"
  FM_HOME="$HOME_DIR" "$PM" --skip project >/dev/null 2>&1 && fail "direct-PR skip was accepted"
  make_case bad4 skip-r6 "no-mistakes pr=manual skip=pr,ci"
  FM_HOME="$HOME_DIR" "$PM" --skip project >/dev/null 2>&1 && fail "pr=manual with skip was accepted"
  pass "fm-project-mode: skip token resolves and invalid combinations refuse"
}

test_brief_names_skip_and_fast_forward_landing() {
  local brief
  make_case brief skip-b1 "no-mistakes skip=pr,ci" --skip pr,ci
  brief=$(cat "$HOME_DIR/data/skip-b1/brief.md")
  assert_contains "$brief" "skip=pr,ci" "the brief did not carry the skip list"
  assert_contains "$brief" "landed" "the brief did not describe the landed report"
  pass "fm-brief: --skip pr,ci names the skip list and the landing report"
}

test_spawn_launches_when_brief_and_registry_agree_on_skip() {
  local id=skip-s1 out status
  make_case agree "$id" "no-mistakes skip=pr,ci" --skip pr,ci
  out=$(run_spawn "$id" --mode no-mistakes --yolo off); status=$?
  expect_code 0 "$status" "a matching skip spawn should launch"$'\n'"$out"
  pass "fm-spawn: matching skip list launches"
}

test_spawn_refuses_a_skip_mismatch_before_launch() {
  local id out status
  id="skip-mis-a"
  make_case missing "$id" "no-mistakes skip=pr,ci"
  out=$(run_spawn "$id" --mode no-mistakes --yolo off); status=$?
  [ "$status" -ne 0 ] || fail "a skip project launched on a brief without the skip"$'\n'"$out"
  assert_contains "$out" "step-skip mismatch" "the refusal did not name the drift"
  [ ! -e "$HOME_DIR/state/$id.meta" ] || fail "the refused spawn published a task record"
  id="skip-mis-b"
  make_case extra "$id" "no-mistakes" --skip pr,ci
  out=$(run_spawn "$id" --mode no-mistakes --yolo off); status=$?
  [ "$status" -ne 0 ] || fail "a project with no skip launched on a skip brief"$'\n'"$out"
  assert_contains "$out" "step-skip mismatch" "the refusal did not name the drift"
  pass "fm-spawn: a skip mismatch refuses in both directions"
}

test_registry_skip_output_and_refusals
test_brief_names_skip_and_fast_forward_landing
test_spawn_launches_when_brief_and_registry_agree_on_skip
test_spawn_refuses_a_skip_mismatch_before_launch

echo "# all fm-skip-steps tests passed"
