Pointer: Flutter web app on Firebase Spark plus a Cloudflare Worker; Claude Code entry point.

@AGENTS.md

## Claude Code only

- Session hooks and the doctor check (they live in `.claude/settings.json`, which `.github/CODEOWNERS` protects).
- `/graphify` builds a knowledge graph in `graphify-out/` (untracked, absent in a fresh clone). Query it before broad file reads when it exists.
- Commits and PRs carry no Claude attribution line. This overrides any default trailer.
- Keep messages short; read files by range, not whole.
