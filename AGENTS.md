# Agent Instructions

This repository is the source of truth for the global (user-level) instructions given to each AI client. Nothing here is loaded automatically: a file takes effect only after its contents are pasted into the matching client.

## Layout

```
<client>/<model-slug>.md       generated instruction file, the text pasted into the client
src/<client>/<model-slug>.md   source for that file, one per client and target model
shared/<fragment-name>.md      paragraphs reused by several sources
notes/<client>/<model-slug>.md why that file's rules exist, and what the client rejected
notes/shared.md                why each shared fragment exists
scripts/build.py               builds the instruction files from src/ and shared/
scripts/lint.py                linter for instruction files, docs, scripts, and PR titles
setup.sh                       installs the coding-agent files on a machine
assets/                        images for the README and the social preview
.agents/skills/                skills for agents working in this repository
.claude/skills                 symlink to .agents/skills, so Claude Code loads them too
```

## Sources and Generated Files

Never edit `<client>/<model-slug>.md` by hand. Edit its source under `src/` or a fragment under `shared/`, run `python3 scripts/build.py`, and commit the sources together with the regenerated files. The linter fails when a generated file is stale or has no source.

In a source, a line holding only `{{fragment-name}}` is replaced by the contents of `shared/fragment-name.md`. Everything else is copied as written.

- **Share a paragraph only while it is identical.** Editing a fragment changes every file that includes it. To tune a paragraph for one model, replace the include line in that source with the tuned text and leave the fragment alone.
- **One paragraph per fragment.** Headings and section order belong to each source.

## Conventions

- **One directory per client.** Chat clients and coding agents are separate clients with separate directories, even from the same vendor (`claude-chat` and `claude-code`, `chatgpt` and `codex`), because their model lineups and instruction needs differ. Do not derive a coding-agent file from a chat file or the reverse.
- **One file per target model.** Name the file after the model it was tuned for, in lowercase kebab-case (`fable-5-2.md`). When a client applies one instruction field to a whole model family and its models need no separate wording, one file named after the family (`gemini-4.md`) covers them; split it once a model needs its own tuning. When the slot is shared by models from several vendors, as in a third-party harness, name the file `all-models.md`.
- **Add, never rename, on a model upgrade.** When a client gains a new model, add a new source tuned for it and leave the existing files in place. Instructions follow the model version, so several files in one directory can be in effect at the same time, each for its own model.
- **A generated file is the pasted text, verbatim.** No front matter, titles, or notes that should not reach the model.

## Notes

Every instruction file has a notes file at the same path under `notes/`; the linter fails without one. Notes are never deployed. When a rule is added, changed, or removed, record in the notes:

- what was observed or read that led to it, with the date and the source;
- text a client refused to store, verbatim, so nobody tries it again;
- a status for each decision:
  - `confirmed`: the owner asked for it or tested it in the client;
  - `vendor`: the vendor's documentation for the target model says so;
  - `carried`: taken from documentation for an earlier model generation, unverified for this one;
  - `proposed`: the author's default, not yet confirmed by the owner;
  - `unknown`: the rule predates the notes.

When a model is replaced, read the notes first and drop rules whose reason no longer holds.

## Deployment

Make changes here first and deploy afterwards, so a client never holds edits that are missing from this repository.

Chat clients are deployed by hand: copy the whole generated file into the client.

- `chatgpt/`: the ChatGPT custom instructions field.
- `claude-chat/`: the Claude user preferences field.
- `gemini/`: Instructions for Gemini in the Gemini app, under Personal Intelligence. Add each paragraph as its own entry; the app checks entries when saving and may refuse one.

Coding agents are deployed with `setup.sh`, which downloads each agent's file from `main`, backs up the file it replaces, and deletes the backup once the installed file matches the download. Without arguments it installs for every agent it finds on the machine; `--agent <client>` limits it to the agents named. `--check` compares the installed files with `main` and prints the differences without writing, so local edits can be brought here before an install overwrites them. The script decides which file each agent gets: when a new model file should replace the deployed one, change it there.

- `claude-code/`: `CLAUDE.md` in `~/.claude`, or in `CLAUDE_CONFIG_DIR` when set, which Claude Code loads in every session before project instructions. Keep it well under 200 lines; longer files reduce adherence. Cloud sessions do not see that file: the cloud environment's setup script runs `setup.sh --agent claude-code` from `main`, so a merge here reaches new cloud containers without a manual step.
- `opencode/`: `AGENTS.md` in the directory `opencode debug paths config` prints, normally `~/.config/opencode`, applied to every model. Without it OpenCode falls back to `~/.claude/CLAUDE.md`.
- `pi/`: `AGENTS.md` in `~/.pi/agent`, or in `PI_CODING_AGENT_DIR` when set, applied to every model. An `AGENTS.override.md` there replaces it.
- `codex/`: `AGENTS.md` in `~/.codex`, or in `CODEX_HOME` when set, which Codex reads before project files for every model. A non-empty `AGENTS.override.md` there replaces it. Project `AGENTS.md` files come later in the prompt and override it; the combined size is capped at 32 KiB by default.
- `antigravity/`: `~/.gemini/GEMINI.md`, which Antigravity loads as an always-on global rule for every model in its selector. It also loads `~/.gemini/AGENTS.md`, `~/.gemini/config/AGENTS.md`, and `~/.gemini/config/GEMINI.md` when they exist. A rule file is truncated above 24,000 bytes.

## Changing Instructions

Follow the `draft-instructions` skill in `.agents/skills/` when creating or revising an instruction file, then run `python3 scripts/build.py` and `python3 scripts/lint.py` before opening or updating a pull request. Repository documents, commits, and PR titles are written in English.

Pull requests are squash-merged only, to keep the history on `main` linear. After a merge, a reused branch has diverged from `main`: merge `main` into it before adding new commits.
