---
trigger: model_decision
description: Writing or editing AGENTS.md, STATE, MAP, DECISIONS, a skill, a playbook, or a rule.
---
# Rule: writing agent docs

- English, imperative, bullets. No intros, motivation paragraphs or emojis.
- Every line must change agent behaviour. If deleting it changes nothing → delete it.
- Concrete: exact paths, commands, names. `Run ./gradlew :app:test`, not "run tests".
- Paths are repo-root-relative, in backticks; placeholders use `<angle>` brackets.
  Lint fails on missing .md/.sh paths, missing module Entry points/Canonical example/Structure paths,
  and missing `.agents/decisions/` or `.agents/archive/` links in `.agents/DECISIONS.md`.
- Point to a canonical example file instead of describing a pattern in prose.
- A prohibition comes with its alternative: "don't X, use Y".
- Plain wording. Keep "never" and capitals for real hard rules; overuse makes models overreact.
- Give a one-line why for non-obvious rules; it lets agents judge edge cases.
- Don't document what code or config already says (versions, dependency lists, file listings).
- One fact, one place; link instead of copying. Deepest scope that covers it: module > rules/ > root.
- Stable anchors: paths and symbol names, not line numbers.
- New rule file → YAML `trigger: model_decision` + `description` (optional `globs:` for opt-in
  auto-sync to `.claude/rules/`, `.cursor/rules/`, `.github/instructions/`), plus `.agents/MAP.md`.
- Tool adapters (CLAUDE.md, GEMINI.md, .github/copilot-instructions.md, .aider.conf.yml,
  .gemini/settings.json) only point to `AGENTS.md`. Move generated rules to `AGENTS.md`.

## Limits (enforced by `scripts/agent-lint.sh`; change both together)

| File | Max lines |
|---|---|
| root `AGENTS.md` | 120 |
| `.agents/STATE.md` | 40 |
| `.agents/MAP.md` and each sub-map | 100 |
| module `AGENTS.md` | 60 |
| skill, playbook, rule | 80 |
| `.agents/DECISIONS.md` | 150 |
| tool adapter | 5 |
| any line of an agent doc | 200 bytes |
| any line of `*MAP.md` or `.agents/DECISIONS.md` | 300 bytes |

Over a limit → split (`.agents/skills/maintenance/SKILL.md`), don't squeeze.
