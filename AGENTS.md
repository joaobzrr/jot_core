# Jot Core Agent Instructions

## Workflow

- Break every task into small, concrete steps.
- Each step should be completable in one focused coding session.
- Always provide the exact code to add or change.
- Reference `_temp/LANGUAGE_SERVER_ARCHITECTURE.md`, `_temp/TASKS.md`, and `~/dev/bzrr/jot_ls` when making architectural decisions.
- Start with fundamental/architectural pieces, then move to features breadth-first ("comendo pelas beiradas").
- Do not add code we do not need immediately.
- After each step, verify the build still works.

## Code Style

- Keep the Jai-native API rich; keep the C ABI thin and boring.
- `abi.jai` contains only `#program_export` wrappers that call into `core.jai`.
- Use protocol-independent types. No LSP or Neovim types in core.
- Prefer synchronous APIs. Let adapters own concurrency.
