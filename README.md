# WorkflowSuggesterPro

macOS app that records recent window activity on this Mac, finds recurring app/window patterns, and asks an LLM (on-device Apple Foundation Models, with cloud fallback) to suggest automations. Suggestions are written as reviewable shell scripts — never executed by the app. Lines outside a small command allow-list (`open`, `cp`, `rsync`, `mkdir`, `osascript`, `shortcuts`, `echo`), and lines that are too long, are commented out as `# BLOCKED (review needed):` before writing. Lines that already start with `#` stay comments.

## Requirements

- macOS 26+, Apple Silicon
- System & App Protection Override (System Settings → Privacy & Security), with control of the entire Mac, so the app can read the focused window title of whichever app is frontmost. App switches are recorded without it; titles are not. If the app is already listed, remove it and add the app again after a rebuild or reinstall (the installed copy is `~/Applications/my-apps/WorkflowSuggester Pro.app`), because the ad-hoc signature changes
- Apple Intelligence for on-device suggestions; or `ANTHROPIC_API_KEY` / `OPENAI_API_KEY` for cloud fallback

Activity is collected by the GUI while it is open and tracking is on. There is no ActivityWatch dependency and no background agent. Events are JSONL in `~/Library/Application Support/WorkflowSuggesterPro/ActivityHistory/`, pruned to the lookback window (1–60 days in Preferences, 14 by default).

## Run

Record history first: `./scripts/build_and_run.sh`, choose **Start Tracking**, and leave the app open. The bundle is built for `arm64`, declares `LSMinimumSystemVersion` 26.0 and `NSAccessibilityUsageDescription`, and is ad-hoc signed (`codesign -s -`).

Day to day, open the installed copy at `~/Applications/my-apps/WorkflowSuggester Pro.app` (Spotlight, Raycast or the Desktop alias). After a rebuild, update it with `~/Workspace/10-19_Operations/11_mac-config/install-my-apps.sh --write`.

Then, from a terminal:

```sh
swift run WorkflowSuggesterPro
```

The CLI reads the history the GUI recorded. If tracking has not run, or Accessibility is off, it says so and does not invent events.

Tests:

```sh
swift test
```

Generated scripts land in `~/Library/Application Support/WorkflowSuggesterPro/GeneratedAutomations/` — review before running.

## Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `ANTHROPIC_API_KEY` | Anthropic API key for cloud fallback | — |
| `OPENAI_API_KEY` | OpenAI API key for cloud fallback | — |
| `WORKFLOWSUGGESTER_FORCE_CLOUD` | Presence-based: any value — even `0` or `false` — skips on-device and uses cloud. Unset to disable. | — |
| `WORKFLOWSUGGESTER_CLOUD_CONSENT` | Presence-based: any value acknowledges that app names and 40-character window titles will be sent to Anthropic/OpenAI. Unset uses the GUI's saved acknowledgement instead. | — |
| `WORKFLOWSUGGESTER_PROVIDER` | Force `anthropic` or `openai`. Auto-detect prefers Anthropic when both keys exist. | auto-detect |
| `ANTHROPIC_MODEL` | Override Anthropic model | `claude-sonnet-4-5` |
| `OPENAI_MODEL` | Override OpenAI model | `gpt-4o-mini` |

These variables apply to the **CLI only**. The GUI reads API keys from the macOS Keychain (Preferences → Cloud API Keys) and ignores the process environment entirely — including `ANTHROPIC_MODEL` / `OPENAI_MODEL` overrides. The GUI stores the cloud-sharing acknowledgement in UserDefaults. The CLI honors that saved flag or `WORKFLOWSUGGESTER_CLOUD_CONSENT`.

## Privacy

- **On-device path (default):** activity history, prompts, and responses stay on this Mac.
- **Cloud path** (forced, or automatic fallback when the on-device model is unavailable and a key is configured): app names and window titles — truncated to 40 characters — are sent to Anthropic/OpenAI. The first cloud call waits for acknowledgement. The GUI asks once and saves the choice. The CLI requires that saved choice or `WORKFLOWSUGGESTER_CLOUD_CONSENT`.
- Cloud fallback triggers only when the on-device model is **unavailable**; other on-device generation errors abort the run rather than falling back.
- Window titles require Accessibility. They are not read with the screen-recording window list.
- Generated scripts are written `0644` (non-executable) to `~/Library/Application Support/WorkflowSuggesterPro/GeneratedAutomations/`. Review before running — `sh script.sh` runs regardless of the exec bit.

## Where things live

- `Sources/` — app and core library code
- `Tests/` — unit tests
- `scripts/` — helpers (e.g. build & open the `.app`)
- `dist/` — build output (gitignored); the installed copy lives in `~/Applications/my-apps/`
- `docs/` — guides (including NotebookLM wiring)
- `archive/` — obsolete files kept for reference, including the retired ActivityWatch client
- `Package.swift` — Swift package definition

## NotebookLM

Dedicated research notebook for this repo: [WorkflowSuggesterPro](https://notebook.google.com/notebook/88b68b2b-6306-438b-a717-c351ff60ccf4).  
Cursor keeps a durable brief in `.cursor/rules/architecture-brief.mdc`. See [`docs/notebooklm.md`](docs/notebooklm.md).
