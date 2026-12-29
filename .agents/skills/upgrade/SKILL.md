---
name: upgrade
description: Pull agent-infrastructure updates from the upstream agent_template repository without overwriting project-owned files.
---
# Skill: upgrade from the template

1. Once: `git remote add template https://github.com/qbitoks/agent_template.git`. Then `git fetch template`.
2. Compare the `agent_template version` line in `scripts/agent-lint.sh` with
   `git show template/main:scripts/agent-lint.sh`. Equal → stop and tell the user.
3. Review `git diff HEAD template/main -- .agents/skills .agents/templates scripts .githooks`
   plus `.agents/rules/writing-agent-docs.md` and `.github/workflows/agent-lint.yml`.
4. Template-owned paths → take upstream, skipping any the project deleted on purpose:
   `.agents/skills/`, `.agents/templates/`, `.agents/rules/writing-agent-docs.md`, `scripts/`,
   `.githooks/`, `.github/workflows/agent-lint.yml`, and adapters (CLAUDE.md, GEMINI.md,
   .aider.conf.yml, .github/copilot-instructions.md, .gemini/settings.json).
   Use `git checkout template/main -- <paths>`; remove upstream-deleted template files
   (e.g. legacy `.agents/playbooks/` when upgrading from pre-2026-12-29).
5. Root `AGENTS.md`: take upstream above the `PROJECT-OWNED BELOW` marker, keep ours below it.
6. `.agents/ignore.md`, `.gitignore`, `.gitattributes`, `.editorconfig`, `.claude/settings.json`
   (if kept): merge new upstream lines by hand.
7. Never overwrite project-owned files: STATE, MAP, DECISIONS, module docs, custom rules/skills, README.
   Skip template-only self-tests (tests/agent-lint.test.sh, .github/workflows/template-ci.yml).
8. Run `sh scripts/agent-lint.sh --fix`; fix errors. Add a DECISIONS line: upgraded to template <version>.
   Offer the commit `docs(agents): upgrade template to <version>`.
