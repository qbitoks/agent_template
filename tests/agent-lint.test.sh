#!/usr/bin/env sh
# Cross-OS POSIX regression test suite for scripts/agent-lint.sh (Linux dash/mawk, macOS BSD, Windows Git Bash).
set -eu

REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
TMP_ROOT="${TMPDIR:-/tmp}/agent-lint-test-$$"
trap 'rm -rf "$TMP_ROOT"' EXIT HUP INT TERM
mkdir -p "$TMP_ROOT"

pass=0
fail=0

clone_repo() {
  dst="$TMP_ROOT/$1"
  rm -rf "$dst"
  mkdir -p "$dst"
  cp -R "$REPO_DIR/." "$dst/"
  printf '%s' "$dst"
}

run_lint() {
  dir="$1"; shift
  out_file="$TMP_ROOT/last.out"
  rc=0
  (cd "$dir" && sh scripts/agent-lint.sh "$@" </dev/null >"$out_file" 2>&1) || rc=$?
  return 0
}

assert_pass() {
  name="$1"; code="$2"
  if [ "$code" -eq 0 ]; then
    echo "PASS: $name"; pass=$((pass + 1))
  else
    echo "FAIL: $name (expected exit 0, got $code)"
    sed 's/^/  | /' "$TMP_ROOT/last.out"
    fail=$((fail + 1))
  fi
}

assert_fail_with() {
  name="$1"; code="$2"; pat="$3"
  if [ "$code" -ne 0 ] && grep -qF -- "$pat" "$TMP_ROOT/last.out"; then
    echo "PASS: $name"; pass=$((pass + 1))
  else
    echo "FAIL: $name (expected exit != 0 matching '$pat', got rc=$code)"
    sed 's/^/  | /' "$TMP_ROOT/last.out"
    fail=$((fail + 1))
  fi
}

assert_output_has() {
  name="$1"; code="$2"; pat="$3"
  if [ "$code" -eq 0 ] && grep -qF -- "$pat" "$TMP_ROOT/last.out"; then
    echo "PASS: $name"; pass=$((pass + 1))
  else
    echo "FAIL: $name (expected exit 0 with '$pat', got rc=$code)"
    sed 's/^/  | /' "$TMP_ROOT/last.out"
    fail=$((fail + 1))
  fi
}

# T1: Clean repo passes with zero warnings
d=$(clone_repo t1)
run_lint "$d"
assert_pass "T1a clean repo passes" "$rc"
if grep -q '^WARN:' "$TMP_ROOT/last.out"; then
  echo "FAIL: T1b clean repo emitted unexpected WARN"
  sed 's/^/  | /' "$TMP_ROOT/last.out"
  fail=$((fail + 1))
else
  echo "PASS: T1b clean repo has zero warnings"; pass=$((pass + 1))
fi

# T2: Bootstrap cleanup - delete unused adapters, configs, ignore files, .github
d=$(clone_repo t2)
rm -f "$d/CLAUDE.md" "$d/GEMINI.md" "$d/.aider.conf.yml" "$d/.aiderignore" "$d/.codeiumignore" "$d/.geminiignore" "$d/.cursorignore" "$d/.cursorindexingignore"
rm -rf "$d/.github" "$d/.claude" "$d/.gemini"
run_lint "$d"
assert_pass "T2a deleting unused adapters & ignore files passes" "$rc"
run_lint "$d" --fix
if [ "$rc" -eq 0 ] && [ ! -f "$d/CLAUDE.md" ] && [ ! -f "$d/.aiderignore" ] && [ ! -f "$d/.cursorignore" ]; then
  echo "PASS: T2b --fix does not resurrect deleted optional adapters/ignores"; pass=$((pass + 1))
else
  echo "FAIL: T2b --fix resurrected deleted optional files (rc=$rc)"; fail=$((fail + 1))
fi

# T3: Missing .agents/MAP.md fails cleanly (never hangs on stdin)
d=$(clone_repo t3)
rm -f "$d/.agents/MAP.md"
run_lint "$d"
assert_fail_with "T3 missing .agents/MAP.md fails cleanly without hang" "$rc" "missing required file .agents/MAP.md"

# T4: Spaces & Cyrillic broken .md links are caught
d=$(clone_repo t4)
mkdir -p "$d/my vault/00 inbox"
printf '# Inbox\nSee `my vault/00 inbox/MISSING.md` and `my vault/Битая.md`\n' > "$d/my vault/00 inbox/AGENTS.md"
printf '\n- `my vault/00 inbox/` — inbox — `my vault/00 inbox/NO_SUCH.md`\n' >> "$d/.agents/MAP.md"
run_lint "$d" --fix
assert_fail_with "T4a broken link with spaces caught" "$rc" "my vault/00 inbox/MISSING.md"
assert_fail_with "T4b broken Cyrillic link caught" "$rc" "my vault/Битая.md"
assert_fail_with "T4c broken MAP 2nd-col link with spaces caught" "$rc" "my vault/00 inbox/NO_SUCH.md"

# T5: Bare .md names in prose & non-path bullets in MAP do not false-positive
d=$(clone_repo t5)
printf '\n- Mention `STATE.md` and `SKILL.md` without error.\n' >> "$d/AGENTS.md"
printf '\n## Notes\n- Run `npm test` to verify.\n' >> "$d/.agents/MAP.md"
run_lint "$d"
assert_pass "T5 bare .md names & non-path MAP bullet do not false-positive" "$rc"

# T6: Unlisted parent module not masked by child in MAP
d=$(clone_repo t6)
mkdir -p "$d/src/a/b"
printf '# A\n' > "$d/src/a/AGENTS.md"
printf '# B\n' > "$d/src/a/b/AGENTS.md"
printf '\n- `src/a/b/` — B — `src/a/b/AGENTS.md`\n' >> "$d/.agents/MAP.md"
run_lint "$d" --fix
assert_output_has "T6 unlisted parent src/a/AGENTS.md warned despite child src/a/b/" "$rc" "src/a/AGENTS.md is not listed"

# T7: Commented-out ref in parent AGENTS.md does not silence unlisted child warning
d=$(clone_repo t7)
mkdir -p "$d/src/x/y"
printf '# X\n<!-- `src/x/y/` -->\n' > "$d/src/x/AGENTS.md"
printf '# Y\n' > "$d/src/x/y/AGENTS.md"
printf '\n- `src/x/` — X — `src/x/AGENTS.md`\n' >> "$d/.agents/MAP.md"
run_lint "$d" --fix
assert_output_has "T7 commented parent ref does not hide unlisted child" "$rc" "src/x/y/AGENTS.md is not listed"

# T8: Nested rules in .agents/rules/<subpath>/ are linted for limits and MAP index
d=$(clone_repo t8)
mkdir -p "$d/.agents/rules/backend"
awk 'BEGIN { print "# SQL"; for (i = 1; i <= 85; i++) print "- rule " i }' > "$d/.agents/rules/backend/sql.md"
run_lint "$d"
assert_fail_with "T8a nested rule over 80 lines fails" "$rc" ".agents/rules/backend/sql.md:"
if grep -qF -- ".agents/rules/backend/sql.md is missing from" "$TMP_ROOT/last.out"; then
  echo "PASS: T8b nested rule missing from MAP warned"; pass=$((pass + 1))
else
  echo "FAIL: T8b nested rule missing from MAP not warned"
  sed 's/^/  | /' "$TMP_ROOT/last.out"
  fail=$((fail + 1))
fi

# T9: DECISIONS.md allows 220B entry with valid ADR link, fails >300B, catches broken ADR link
d=$(clone_repo t9)
mkdir -p "$d/.agents/decisions"
printf '# 0001\n' > "$d/.agents/decisions/0001-pg-jsonb-projections.md"
printf '\n2026-12-29 | architecture | Use PostgreSQL JSONB projections instead of loading full multi-megabyte documents into JVM heap memory | avoids OOM on large projects | .agents/decisions/0001-pg-jsonb-projections.md\n' >> "$d/.agents/DECISIONS.md"
printf '2026-12-29 | legacy | Removed old src/deleted/OldService.kt | replaced by new pipeline\n' >> "$d/.agents/DECISIONS.md"
run_lint "$d"
assert_pass "T9a DECISIONS.md 220B entry with valid ADR & deleted code path passes" "$rc"
printf '2026-12-29 | arch | Bad ADR link | test | .agents/decisions/9999-missing.md\n' >> "$d/.agents/DECISIONS.md"
run_lint "$d"
assert_fail_with "T9b broken ADR link in DECISIONS.md caught" "$rc" ".agents/decisions/9999-missing.md"
printf '2026-12-29 | arch | %s | why\n' "$(awk 'BEGIN { for (i=0;i<300;i++) printf "x" }')" >> "$d/.agents/DECISIONS.md"
run_lint "$d"
assert_fail_with "T9c DECISIONS.md >300B line fails with compress/ADR hint" "$rc" "compress it"

# T10: GEMINI.md and .aider.conf.yml content validation
d=$(clone_repo t10)
printf '# empty\n' > "$d/GEMINI.md"
printf 'model: gpt-4\n' > "$d/.aider.conf.yml"
run_lint "$d"
assert_fail_with "T10a GEMINI.md without AGENTS.md import fails" "$rc" "GEMINI.md"
assert_fail_with "T10b .aider.conf.yml without AGENTS.md fails" "$rc" ".aider.conf.yml"

# T11: .claude/settings.json checked for Read and Edit secret deny with actionable hint
d=$(clone_repo t11)
printf '{ "permissions": { "deny": ["Read(**/.env)"] } }\n' > "$d/.claude/settings.json"
run_lint "$d"
assert_fail_with "T11 .claude/settings.json missing deny fails with copy-paste hint" "$rc" '"Edit(**/.env)"'

# T12: Skills frontmatter validation
d=$(clone_repo t12)
mkdir -p "$d/.agents/skills/bad-skill"
printf '# No frontmatter\n' > "$d/.agents/skills/bad-skill/SKILL.md"
run_lint "$d"
assert_fail_with "T12 skill without valid name/description frontmatter fails" "$rc" ".agents/skills/bad-skill/SKILL.md"

# T13: Inline HTML comment inside backticks does not swallow rest of line
d=$(clone_repo t13)
printf '\n- Marker `<!-- foo` and broken `.agents/does-not-exist.md`.\n' >> "$d/AGENTS.md"
run_lint "$d"
assert_fail_with "T13 backticked <!-- does not hide later broken link" "$rc" ".agents/does-not-exist.md"

# T14: Recursive sub-sub-map discovery & orphan MAP.md warning
d=$(clone_repo t14)
mkdir -p "$d/apps/mobile/ios" "$d/orphan"
printf '# Apps\n- `apps/mobile/` — mobile — `apps/mobile/MAP.md`\n' > "$d/apps/MAP.md"
printf '# Mobile\n- `apps/mobile/ios/` — iOS — `apps/mobile/ios/AGENTS.md`\n' > "$d/apps/mobile/MAP.md"
printf '# iOS\n' > "$d/apps/mobile/ios/AGENTS.md"
printf '# Orphan\n' > "$d/orphan/MAP.md"
printf '\n- `apps/` — apps — `apps/MAP.md`\n' >> "$d/.agents/MAP.md"
run_lint "$d" --fix
assert_output_has "T14a orphan MAP.md warned while nested sub-sub-map accepted" "$rc" "orphan/MAP.md is not linked"
if grep -qF "apps/mobile/ios/AGENTS.md is not listed" "$TMP_ROOT/last.out"; then
  echo "FAIL: T14b nested sub-sub-map module falsely warned as unlisted"; fail=$((fail + 1))
else
  echo "PASS: T14b nested sub-sub-map module recognized as listed"; pass=$((pass + 1))
fi

# T15: Deleting root CLAUDE.md cleans orphan nested stubs on --fix
d=$(clone_repo t15)
mkdir -p "$d/pkg/core"
printf '# Core\n' > "$d/pkg/core/AGENTS.md"
printf '\n- `pkg/core/` — core — `pkg/core/AGENTS.md`\n' >> "$d/.agents/MAP.md"
run_lint "$d" --fix
rm -f "$d/CLAUDE.md"
run_lint "$d" --fix
if [ "$rc" -eq 0 ] && [ ! -f "$d/pkg/core/CLAUDE.md" ]; then
  echo "PASS: T15 deleting root CLAUDE.md cleans orphan nested stubs on --fix"; pass=$((pass + 1))
else
  echo "FAIL: T15 orphan nested CLAUDE.md stub remained (rc=$rc)"
  sed 's/^/  | /' "$TMP_ROOT/last.out"
  fail=$((fail + 1))
fi

# T16: CRLF line endings in ignore.md, CLAUDE.md, GEMINI.md, .gitignore pass
d=$(clone_repo t16)
for f in .agents/ignore.md CLAUDE.md .gitignore GEMINI.md; do
  awk '{ printf "%s\r\n", $0 }' "$d/$f" > "$d/$f.tmp" && mv "$d/$f.tmp" "$d/$f"
done
run_lint "$d"
assert_pass "T16 CRLF in ignore.md, CLAUDE.md, GEMINI.md, .gitignore passes" "$rc"

# T17: Live code-path verification in module AGENTS.md (Entry points, Canonical example, Structure)
d=$(clone_repo t17)
mkdir -p "$d/src/billing/handlers"
printf 'ok\n' > "$d/src/billing/PaymentService.kt"
cat <<'EOF' > "$d/src/billing/AGENTS.md"
# Billing
## Entry points
- `src/billing/PaymentService.kt` — main entry
- `src/billing/MissingEntry.kt` — stale path
- `PaymentCoordinator` — bare symbol name should NOT be checked as path
- `src/billing/.../Truncated.kt` — ellipsis path should NOT be checked as path
## Canonical example
- `src/billing/MissingExample.kt` — stale example
## Structure (non-obvious parts only)
- `src/billing/handlers/` — HTTP handlers
- `src/billing/deleted-dir/` — stale dir
## Commands
- `./gradlew :billing:test` — should NOT be checked as file path
EOF
printf '\n- `src/billing/` — billing — `src/billing/AGENTS.md`\n' >> "$d/.agents/MAP.md"
run_lint "$d" --fix
assert_fail_with "T17a stale Entry point caught" "$rc" "src/billing/MissingEntry.kt"
assert_fail_with "T17b stale Canonical example caught" "$rc" "src/billing/MissingExample.kt"
assert_fail_with "T17c stale Structure dir caught" "$rc" "src/billing/deleted-dir/"
if grep -qF "./gradlew" "$TMP_ROOT/last.out"; then
  echo "FAIL: T17d Commands bullet falsely flagged as path"; fail=$((fail + 1))
else
  echo "PASS: T17d Commands bullet not flagged as path"; pass=$((pass + 1))
fi
if grep -qE "PaymentCoordinator|Truncated\.kt" "$TMP_ROOT/last.out"; then
  echo "FAIL: T17e bare symbol or ellipsis path falsely flagged as missing path"
  sed 's/^/  | /' "$TMP_ROOT/last.out"
  fail=$((fail + 1))
else
  echo "PASS: T17e bare symbol names and ellipsis paths not flagged as missing paths"; pass=$((pass + 1))
fi

# T18: Bootstrap state consistency (status: uninitialized vs active, <TBD>, PROJECT-OWNED BELOW)
d=$(clone_repo t18)
mkdir -p "$d/src/app"
printf '# App\n' > "$d/src/app/AGENTS.md"
printf '\n- `src/app/` — app — `src/app/AGENTS.md`\n' >> "$d/.agents/MAP.md"
run_lint "$d" --fix
assert_output_has "T18a warns when status: uninitialized but MAP already has areas" "$rc" "status: uninitialized"

sed 's/status: uninitialized/status: active/' "$d/.agents/STATE.md" > "$d/.agents/STATE.md.tmp"
mv "$d/.agents/STATE.md.tmp" "$d/.agents/STATE.md"
run_lint "$d"
assert_output_has "T18b warns when status: active but AGENTS.md still has <TBD>" "$rc" "<TBD>"

grep -v 'PROJECT-OWNED BELOW' "$d/AGENTS.md" > "$d/AGENTS.md.tmp"
mv "$d/AGENTS.md.tmp" "$d/AGENTS.md"
run_lint "$d"
assert_output_has "T18c warns when PROJECT-OWNED BELOW marker is removed" "$rc" "PROJECT-OWNED BELOW"

# T19: MAP.md allows 240B UTF-8/Cyrillic line (<=300B) and rejects >300B
d=$(clone_repo t19)
mkdir -p "$d/10-areas/Личные финансы и налоги"
printf '# Финансы\n' > "$d/10-areas/Личные финансы и налоги/AGENTS.md"
printf '\n- `10-areas/Личные финансы и налоги/` — учёт доходов, расходов, бюджета и налоговых деклараций — `10-areas/Личные финансы и налоги/AGENTS.md`\n' >> "$d/.agents/MAP.md"
run_lint "$d" --fix
assert_pass "T19a MAP.md >200B Cyrillic line passes under 300B limit" "$rc"
printf '\n- %s\n' "$(awk 'BEGIN { for (i=0;i<305;i++) printf "a" }')" >> "$d/.agents/MAP.md"
run_lint "$d"
assert_fail_with "T19b MAP.md >300B line fails" "$rc" "over 300 bytes"

# T20: Opt-in path-scoped rules sync (.claude/rules, .cursor/rules, .github/instructions) + custom preservation
d=$(clone_repo t20)
mkdir -p "$d/.agents/rules/db" "$d/.claude/rules" "$d/.cursor/rules" "$d/.github/instructions"
cat <<'EOF' > "$d/.agents/rules/db/sql.md"
---
trigger: model_decision
description: Editing SQL migrations
globs: "**/*.sql, db/migrations/**"
---
# Rule: SQL migrations

- Always make migrations backwards-compatible.
EOF
printf '\n- `.agents/rules/db/sql.md` — editing SQL migrations\n' >> "$d/.agents/MAP.md"
printf '# Custom hand-written Claude rule\n' > "$d/.claude/rules/custom.md"
run_lint "$d"
assert_fail_with "T20a detects missing path-scoped rule mirror before --fix" "$rc" ".claude/rules/db-sql.md"
run_lint "$d" --fix
assert_pass "T20b --fix syncs path-scoped rules across Claude, Cursor, Copilot" "$rc"
if grep -qF -- '- "**/*.sql"' "$d/.claude/rules/db-sql.md" \
  && grep -qF -- '- "db/migrations/**"' "$d/.claude/rules/db-sql.md" \
  && grep -qF -- 'alwaysApply: false' "$d/.cursor/rules/db-sql.mdc" \
  && grep -qF -- 'globs: "**/*.sql, db/migrations/**"' "$d/.cursor/rules/db-sql.mdc" \
  && grep -qF -- 'applyTo: "**/*.sql,db/migrations/**"' "$d/.github/instructions/db-sql.instructions.md" \
  && [ -f "$d/.claude/rules/custom.md" ]; then
  echo "PASS: T20c generated mirrors match tool schemas and preserve custom files"; pass=$((pass + 1))
else
  echo "FAIL: T20c generated mirror content mismatch"
  head -n 20 "$d/.claude/rules/db-sql.md" "$d/.cursor/rules/db-sql.mdc" "$d/.github/instructions/db-sql.instructions.md" 2>&1 | sed 's/^/  | /'
  fail=$((fail + 1))
fi
rm -f "$d/.agents/rules/db/sql.md"
grep -v 'db/sql.md' "$d/.agents/MAP.md" > "$d/.agents/MAP.md.tmp" && mv "$d/.agents/MAP.md.tmp" "$d/.agents/MAP.md"
run_lint "$d" --fix
if [ "$rc" -eq 0 ] && [ ! -f "$d/.claude/rules/db-sql.md" ] && [ ! -f "$d/.cursor/rules/db-sql.mdc" ] && [ ! -f "$d/.github/instructions/db-sql.instructions.md" ] && [ -f "$d/.claude/rules/custom.md" ]; then
  echo "PASS: T20d --fix cleans orphan generated rule mirrors without deleting custom files"; pass=$((pass + 1))
else
  echo "FAIL: T20d orphan mirror cleanup failed (rc=$rc)"; fail=$((fail + 1))
fi

# T21: Opt-in .claude/skills/ sync + custom Claude skill preservation + orphan cleanup
d=$(clone_repo t21)
mkdir -p "$d/.claude/skills/my-custom"
printf -- '---\nname: my-custom\ndescription: Custom Claude-only skill.\n---\n# Custom\n' > "$d/.claude/skills/my-custom/SKILL.md"
run_lint "$d"
assert_fail_with "T21a detects missing .claude/skills mirror when .claude/skills/ exists" "$rc" ".claude/skills/bootstrap/SKILL.md"
run_lint "$d" --fix
assert_pass "T21b --fix syncs .agents/skills to .claude/skills" "$rc"
if head -n 1 "$d/.claude/skills/bootstrap/SKILL.md" | grep -qxF -- '---' \
  && grep -qF -- 'GENERATED from .agents/skills/bootstrap/SKILL.md' "$d/.claude/skills/bootstrap/SKILL.md" \
  && [ -f "$d/.claude/skills/my-custom/SKILL.md" ]; then
  echo "PASS: T21c synced Claude skill starts with YAML frontmatter and preserves custom skill"; pass=$((pass + 1))
else
  echo "FAIL: T21c Claude skill mirror format invalid"
  head -n 10 "$d/.claude/skills/bootstrap/SKILL.md" | sed 's/^/  | /'
  fail=$((fail + 1))
fi
mkdir -p "$d/.claude/skills/removed-skill"
printf -- '---\nname: removed-skill\ndescription: old\n---\n<!-- GENERATED from .agents/skills/removed-skill/SKILL.md by scripts/agent-lint.sh --fix. Edit that file, not this one. -->\n# Old\n' > "$d/.claude/skills/removed-skill/SKILL.md"
run_lint "$d" --fix
if [ "$rc" -eq 0 ] && [ ! -e "$d/.claude/skills/removed-skill" ] && [ -f "$d/.claude/skills/my-custom/SKILL.md" ]; then
  echo "PASS: T21d --fix cleans orphan generated .claude/skills mirror and preserves custom skill"; pass=$((pass + 1))
else
  echo "FAIL: T21d orphan Claude skill cleanup failed (rc=$rc)"; fail=$((fail + 1))
fi

echo ""
echo "SUMMARY: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
