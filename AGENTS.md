# Agent instructions

## Writing

- **Write repository text in English**: documentation, comments, CLI messages, and other authored text. Use another language when the content requires it, such as multilingual font specimens, quoted source material, or language-specific test fixtures.
- **Be concise and substantive.** Write for technically proficient readers. Omit filler, repeated explanations, and obvious details; retain constraints, assumptions, trade-offs, and failure modes needed to use or review the work.
- **Make the information hierarchy visible.** Emphasize decisive facts and constraints. Prefer tables for comparisons, diagrams for relationships and flows, and ASCII sketches for compact layouts. Use visuals when they convey the information more clearly than prose; avoid decoration and redundant summaries.

## Working rules

- **Prefer modern tools when installed and compatible with the task.** Use `uv run` / `uvx` for Python execution and tools; use `bun` / `bunx` instead of `npm`, `npx`, `pnpm`, and similar tools. Respect runtime and package-manager requirements of existing build environments.
- Preserve unrelated user changes.
- Do not push or force-push without an explicit request. Publishing tags, releases, or images also requires an explicit request.
- Edit sources, then regenerate artifacts. Never hand-edit showcase references in `docs/imgs/generated/`.
- Keep build outputs and caches out of commits. Keep local caches and scratch results under `.cache/` (`.cache/verda`, `.cache/nix`, `.cache/output/<label>`), not in new root directories. `build.sh` **deletes `_output`**: move a result you still need to `.cache/output/<label>` first.
- Keep shell paths quoted and handle spaces and leading dashes. Preserve build-plan content hashing for the Iosevka `dist` cache; sharing it across different plans can package obsolete fonts.

## Validation

Run checks appropriate to the change. Report what passed and what could not be verified.

| Change | Check |
| --- | --- |
| Python or shell behavior | `uv run python -m unittest discover -s tests -v` |
| Nix flake or packaging | `NIX_CACHE=.cache/nix ./tests/test-flake.sh` (runs `nixos/nix` in Docker) |
| Font plan, builder, or patcher | Full font build: `VERDA_CACHE=.cache/verda ./build.sh` |
| Generated fonts | Run `src/check_opentype_features.py` against the built TTFs and the selected build plan |
| Glyphs or showcase rendering | Regenerate with `src/generate_showcase_matrix.py`, inspect the images, and compare against committed references |
| Documentation only | Check accuracy, links, and formatting; no font build needed |

Use `.github/workflows/pr.yaml` for exact CI commands and `docs/RELEASING.md` for the release procedure. RC PR descriptions become release notes.
