#!/usr/bin/env sh
# agent_template version: 2026-12-29
# Checks agent docs (size limits, broken paths, MAP index, adapters, skills) and generated files.
# Usage: sh scripts/agent-lint.sh [--fix]
#   --fix  first regenerates enabled tool ignore files (from .agents/ignore.md) and CLAUDE.md stubs.
# Exit 1 on any ERROR; WARN and NOTE never fail. Limits mirror .agents/rules/writing-agent-docs.md.
cd "$(dirname "$0")/.." || exit 1
fix=0; [ "${1:-}" = --fix ] && fix=1
fail=0
nl='
'
IFS=$nl; set -f # split command output on newlines only, never glob

err() { IFS=' '; printf 'ERROR: %s\n' "$*"; IFS=$nl; fail=1; }
warn() { IFS=' '; printf 'WARN: %s\n' "$*"; IFS=$nl; }
exist() { for f in "$@"; do [ -f "$f" ] && printf '%s\n' "$f"; done; }
has_line() { # exact-line file (CRLF-tolerant)
  [ -f "$2" ] && awk -v want="$1" '{ sub(/\r$/, ""); if ($0 == want) ok = 1 } END { exit !ok }' "$2"
}
has_substr() { # literal-substring file
  [ -f "$2" ] && grep -qF -- "$1" "$2" 2>/dev/null
}

# Repo files: tracked + untracked minus .gitignore'd (fast, skips deps). Outside git: find with pruning.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  in_git=1; all=$(git -c core.quotePath=false ls-files -co --exclude-standard)
else
  in_git=0; all=$(find . \( -name .git -o -name node_modules -o -name .venv -o -name venv -o -name vendor \
    -o -name build -o -name dist -o -name out -o -name target -o -name .gradle -o -name Pods -o -name .next \
    -o -name .nuxt -o -name .dart_tool -o -name DerivedData \) -prune -o -type f -print | sed 's|^\./||')
fi
named() { exist $(printf '%s\n' "$all" | grep -E "(^|/)$1\$" | grep -v '^\.agents/archive/'); }

# Print files with HTML comments and fenced code blocks blanked out; line numbers stay intact.
# Tracks inline backticks so `<!--` inside code spans never opens a comment.
strip() {
  [ $# -eq 0 ] && return 0
  awk 'FNR == 1 { inc = 0; fch = ""; flen = 0 }
    { sub(/\r$/, "") }
    fch != "" {
      if (match($0, "^ *[" fch "]+ *$")) {
        s = $0; gsub(/ /, "", s)
        if (length(s) >= flen) { fch = ""; flen = 0 }
      }
      print ""; next
    }
    /^ *(```|~~~)/ {
      s = $0; sub(/^ */, "", s); fch = substr(s, 1, 1); flen = 0
      while (substr(s, flen + 1, 1) == fch) flen++
      print ""; next
    }
    {
      out = ""; line = $0; code = 0; n = length(line); i = 1
      while (i <= n) {
        if (inc) {
          j = index(substr(line, i), "-->")
          if (!j) break
          i += j + 2; inc = 0; continue
        }
        c = substr(line, i, 1)
        if (c == "`") {
          k = 0; while (substr(line, i + k, 1) == "`") k++
          out = out substr(line, i, k)
          if (code == 0) code = k
          else if (code == k) code = 0
          i += k; continue
        }
        if (code == 0 && substr(line, i, 4) == "<!--") { inc = 1; i += 4; continue }
        out = out c; i++
      }
      print out
    }' "$@"
}

# "line:path" for backticked repo-relative paths: tokens with "/" ending in .md/.sh (UTF-8 & space safe);
# in MAP list items whose first token starts right after "- `", also check that token (e.g. dirs).
refs() { # is_map file
  [ -f "$2" ] || return 0
  strip "$2" | awk -v map="$1" '{
    orig = $0; s = $0; first = 1; map_item = (map && orig ~ /^[ \t]*- `/)
    while ((i = index(s, "`")) > 0) {
      s = substr(s, i + 1); j = index(s, "`"); if (!j) break
      t = substr(s, 1, j - 1); s = substr(s, j + 1)
      if (t != "" && t !~ /[<>*?{}$|@;:=]|YYYY|NNNN/) {
        if (map_item && first) {
          print NR ":" t
        } else if (index(t, "/") > 0 && t !~ /^[ \t-]/ && t !~ / -/) {
          if (t !~ / / && t ~ /[^\/]\.(md|sh)$/) print NR ":" t
          else if (t ~ / / && t ~ /[^\/]\.md$/ && t !~ /^(sh|bash|git|cat|rm|cp|mv|ls|cd|echo|printf|grep|awk|sed|find|open|see|read|edit|run) /) print NR ":" t
        }
      }
      first = 0
    }
  }'
}

# ---- required core files ----
for req in AGENTS.md .agents/STATE.md .agents/MAP.md .agents/DECISIONS.md .agents/ignore.md; do
  [ -f "$req" ] || err "missing required file $req"
done

# ---- generated files: enabled tool ignore files and CLAUDE.md stubs ----
gen() { # file content
  if [ -f "$1" ]; then
    cur=$(awk '{ sub(/\r$/, ""); print }' "$1")
    [ "$cur" = "$2" ] && return 0
  fi
  if [ "$fix" -eq 1 ]; then printf '%s\n' "$2" > "$1" && echo "fixed: wrote $1"
  else err "$1 is missing or out of date; run: sh scripts/agent-lint.sh --fix"; fi
}
block() {
  [ -f .agents/ignore.md ] || return 0
  awk -v b="$1" '{ sub(/\r$/, "") } $0 ~ "^```" b "[ \t]*$" { on = 1; next } on && /^```/ { on = 0 } on' .agents/ignore.md
}

if [ -f .agents/ignore.md ]; then
  secrets=$(block ignore-secrets); bulk=$(block ignore-bulk)
  if [ -z "$secrets" ] || [ -z "$bulk" ]; then
    err ".agents/ignore.md needs fenced blocks ignore-secrets and ignore-bulk"
  else
    hdr="# GENERATED from .agents/ignore.md by scripts/agent-lint.sh --fix. Edit that file, not this one."
    gen .ignore "$hdr$nl$secrets$nl$bulk"
    if [ -f .cursorignore ] || [ -f .cursorindexingignore ]; then
      gen .cursorignore "$hdr$nl$secrets"
      gen .cursorindexingignore "$hdr$nl$bulk"
    fi
    [ -f .codeiumignore ] && gen .codeiumignore "$hdr$nl$secrets$nl$bulk"
    if [ -f .aiderignore ] || [ -f .aider.conf.yml ]; then gen .aiderignore "$hdr$nl$secrets$nl$bulk"; fi
    if [ -f .geminiignore ] || [ -f GEMINI.md ] || [ -f .gemini/settings.json ]; then
      gen .geminiignore "$hdr$nl$secrets$nl$bulk"
    fi
    for p in $secrets; do
      case $p in '' | '#'*) continue ;; esac
      has_line "$p" .gitignore || err ".gitignore lacks secret pattern $p (from .agents/ignore.md)"
      case $p in '!'*) continue ;; esac
      if [ -f .claude/settings.json ]; then
        if ! has_substr "Read(**/$p)" .claude/settings.json && ! has_substr "Read($p)" .claude/settings.json; then
          err ".claude/settings.json lacks permissions.deny Read(**/$p) (from .agents/ignore.md)"
        fi
      fi
    done
  fi
fi

# Claude Code: if root CLAUDE.md is kept, every nested AGENTS.md needs a CLAUDE.md stub next to it.
stub="@AGENTS.md$nl<!-- Claude Code entry point: rules live in AGENTS.md next to this file. Do not add rules here. -->"
agents=$(named 'AGENTS\.md')
if [ -f CLAUDE.md ]; then
  for f in $agents; do
    c=$(dirname "$f")/CLAUDE.md; c=${c#./}
    if [ ! -f "$c" ]; then gen "$c" "$stub"
    elif ! has_line '@AGENTS.md' "$c" && ! has_line '@./AGENTS.md' "$c"; then
      err "$c must import its AGENTS.md (line: @AGENTS.md)"
    fi
  done
fi
for c in $(named 'CLAUDE\.md'); do
  orphan=0
  [ ! -f "$(dirname "$c")/AGENTS.md" ] && orphan=1
  [ "$c" != CLAUDE.md ] && [ ! -f CLAUDE.md ] && orphan=1
  [ "$orphan" -eq 0 ] && continue
  cur=$(awk '{ sub(/\r$/, ""); print }' "$c")
  [ "$cur" = "$stub" ] || continue
  if [ "$fix" -eq 1 ]; then rm -f "$c" && echo "fixed: removed $c (orphan stub)"
  else err "$c is an orphan stub; run --fix"; fi
done

# Other enabled adapters must actually point to AGENTS.md.
if [ -f GEMINI.md ] && ! has_line '@./AGENTS.md' GEMINI.md && ! has_line '@AGENTS.md' GEMINI.md; then
  err "GEMINI.md must import AGENTS.md (line: @./AGENTS.md)"
fi
for a in .aider.conf.yml .github/copilot-instructions.md .gemini/settings.json; do
  [ -f "$a" ] && ! has_substr 'AGENTS.md' "$a" && err "$a must reference AGENTS.md"
done

# ---- discover maps (recursive), modules, rules, skills, playbooks ----
modules=$(printf '%s\n' "$agents" | grep -v '^AGENTS\.md$')
maps=$(exist .agents/MAP.md)
while [ -n "$maps" ]; do
  added=0
  for m in $maps; do
    for r in $(refs 1 "$m"); do
      p=${r#*:}
      case $p in *MAP.md) ;; *) continue ;; esac
      [ -f "$p" ] || continue
      case "$nl$maps$nl" in *"$nl$p$nl"*) continue ;; esac
      maps="$maps$nl$p"; added=1
    done
  done
  [ "$added" -eq 0 ] && break
done
for m in $(named 'MAP\.md'); do
  case "$nl$maps$nl" in *"$nl$m$nl"*) ;; *) warn "$m is not linked from .agents/MAP.md" ;; esac
done

rules=$(exist $(printf '%s\n' "$all" | grep -E '^\.agents/rules/.+\.md$'))
skills=$(exist $(printf '%s\n' "$all" | grep -E '^\.agents/skills/[^/]+/SKILL\.md$'))
playbooks=$(exist $(printf '%s\n' "$all" | grep -E '^\.agents/playbooks/.+\.md$'))

# Validate Agent Skills frontmatter (name matches directory; description required).
for s in $skills; do
  dir=$(basename "$(dirname "$s")")
  chk=$(awk -v d="$dir" '
    { sub(/\r$/, "") }
    NR == 1 { if ($0 != "---") { print "missing YAML frontmatter"; exit } in_fm = 1; next }
    in_fm && $0 == "---" { in_fm = 0; closed = 1; exit }
    in_fm && $0 ~ /^name:[ \t]*/ { n = $0; sub(/^name:[ \t]*/, "", n); gsub(/^["'\'']|["'\'']$/, "", n); want_desc = 0; next }
    in_fm && $0 ~ /^description:[ \t]*/ {
      desc = $0; sub(/^description:[ \t]*/, "", desc)
      want_desc = (desc == "" || desc ~ /^[>|][-+]?$/) ? 1 : 0; next
    }
    in_fm && want_desc && $0 ~ /^[ \t]+[^ \t]/ { desc = $0; want_desc = 0; next }
    in_fm && want_desc && $0 !~ /^[ \t]*$/ { want_desc = 0 }
    END {
      if (!closed) { print "unclosed YAML frontmatter"; exit }
      if (n != d) print "frontmatter name (" n ") must match folder (" d ")"
      else if (want_desc || desc == "") print "frontmatter missing description"
    }' "$s")
  [ -z "$chk" ] || err "$s: $chk"
done

# ---- size limits ----
hint="split it (.agents/skills/maintenance/SKILL.md)"
limit() { # max files...
  max=$1; shift
  for f in "$@"; do
    [ -f "$f" ] || continue
    n=$(awk 'END { print NR }' "$f")
    [ "$n" -le "$max" ] || err "$f: $n lines, limit $max; $hint"
  done
}
limit 120 AGENTS.md
limit 60 $modules
limit 40 .agents/STATE.md
limit 100 $maps
limit 150 .agents/DECISIONS.md
limit 80 $rules $skills $playbooks
hint="adapters only point to AGENTS.md; move the rules there"
limit 5 $(named 'CLAUDE\.md') GEMINI.md .github/copilot-instructions.md .aider.conf.yml .gemini/settings.json

docs=$(exist AGENTS.md $modules .agents/STATE.md $maps .agents/ignore.md $rules $skills $playbooks)
if [ -n "$docs" ]; then
  LC_ALL=C awk '{ sub(/\r$/, "") } length($0) > 200 { printf "ERROR: %s:%d: line over 200 bytes; split it\n", FILENAME, FNR; bad = 1 }
    END { exit bad }' $docs || fail=1
fi
if [ -f .agents/DECISIONS.md ]; then
  LC_ALL=C awk '{ sub(/\r$/, "") } length($0) > 300 { printf "ERROR: %s:%d: line over 300 bytes; compress it or link an ADR (.agents/templates/adr.md)\n", FILENAME, FNR; bad = 1 }
    END { exit bad }' .agents/DECISIONS.md || fail=1
fi

# ---- referenced paths exist (DECISIONS is history and may name removed files) ----
for f in $docs; do
  case $f in *MAP.md) m=1 ;; *) m=0 ;; esac
  for r in $(refs "$m" "$f"); do
    p=${r#*:}
    [ -e "$p" ] || err "$f:${r%%:*}: missing path $p (paths are repo-root-relative)"
  done
done

# ---- every module doc and rule is reachable from MAP (or from a parent module doc) ----
has_area_ref() { # text dir
  case $1 in *"\`$2/\`"* | *"\`$2/AGENTS.md\`"* | *"\`$2/MAP.md\`"*) return 0 ;; esac
  return 1
}
index=$(strip $maps)
for f in $modules; do
  d=$(dirname "$f"); p=$d; hit=0
  has_area_ref "$index" "$d" && hit=1
  while [ "$hit" -eq 0 ]; do
    p=$(dirname "$p"); [ "$p" = . ] && break
    if [ -f "$p/AGENTS.md" ]; then
      ptxt=$(strip "$p/AGENTS.md")
      has_area_ref "$ptxt" "$d" && hit=1
    fi
  done
  [ "$hit" -eq 1 ] || warn "$f is not listed in .agents/MAP.md or a parent AGENTS.md (add \`$d/\`)"
done
for r in $rules; do
  case $index in *"\`$r\`"*) ;; *) warn "$r is missing from .agents/MAP.md → Rules index" ;; esac
done

# ---- maintenance reminder: agents have no memory between chats, git does ----
if [ "$in_git" -eq 1 ] && git rev-parse -q --verify HEAD >/dev/null; then
  last=$(git log -1 --format=%H --grep='^docs(agents): maintenance')
  range=HEAD; [ -n "$last" ] && range="$last..HEAD"
  n=$(git rev-list --count "$range")
  if [ "$n" -ge 25 ]; then
    echo "NOTE: $n commits since the last 'docs(agents): maintenance' commit: maintenance due" \
      "(.agents/skills/maintenance/SKILL.md)"
  fi
fi

[ "$fail" -eq 0 ] && echo "agent-lint: OK"
exit "$fail"
