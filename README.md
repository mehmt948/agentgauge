# AgentGauge

A small macOS app that shows the usage of your local **Codex** and **Claude Code** profiles in one window:
Codex plan limits with their reset times, and Claude Code's local token, session and message totals.

![AgentGauge: two Codex profiles with their plan limits and a Claude Code profile with its local activity](docs/screenshot.png)

> [!NOTE]
> AgentGauge is an unofficial tool, not affiliated with or endorsed by Anthropic or OpenAI. It relies on internal
> interfaces of Codex and Claude Code, which can change between versions.

## Install

Requires macOS 14 or later and the [Codex](https://github.com/openai/codex) and/or
[Claude Code](https://github.com/anthropics/claude-code) command-line tool.

### Homebrew

```sh
brew install --cask mehmt948/tap/agentgauge
```

Homebrew removes the download flag, so there's no Gatekeeper warning. Update with `brew upgrade --cask agentgauge`.

### Download

Download `AgentGauge-<version>.dmg` from [Releases](../../releases). The app isn't notarized by Apple, so macOS blocks
downloaded copies. Remove the download flag before opening the DMG, then drag **AgentGauge** to **Applications**:

```sh
xattr -d com.apple.quarantine ~/Downloads/AgentGauge-*.dmg
```

Alternatively, open the DMG and then the app, and allow each one under **System Settings → Privacy & Security →
Open Anyway**. You can check the download against the `.sha256` file attached to the release with
`shasum -a 256 AgentGauge-*.dmg`.

### Build from source

Requires the Swift toolchain (Xcode or the Command Line Tools):

```sh
./build.sh
cp -R "build/AgentGauge.app" /Applications/
```

## Usage

A **profile** is the configuration folder of one of the tools. On first launch the app adds `~/.codex` and `~/.claude`,
plus any other `~/.codex*` or `~/.claude*` folder that holds a sign-in (`auth.json` or `.claude.json`). Use
**Add Profile** for other folders. Removing a card only removes it from the list; the folder isn't touched.

**Refresh** (⌘R) updates all cards.

| | Where the data comes from |
|---|---|
| Codex | `codex app-server`: account, plan limit windows and credits. Needs a ChatGPT sign-in; API keys have no plan limits. |
| Claude Code | `claude auth status --json` for the sign-in, and `stats-cache.json` in the profile for the totals. |

Claude's totals are local activity, not plan limits or billing. Claude Code updates that file only occasionally, so
the card shows which day the numbers run to, and they may include earlier accounts. **View live plan limits** opens
Claude's usage page.

The `codex` and `claude` commands are looked up in `PATH`, `~/.local/bin`, Homebrew, and the npm, Bun, Volta and nvm
folders.

### Privacy

The app has no network code, analytics or credentials handling of its own; the CLIs it starts contact their providers.
It saves only the list of profile folders in its preferences. Cards show the account's email address, so check
screenshots before sharing them.

## Development

```sh
swift build
swift test           # uses temporary folders and fake CLIs, never your real profiles
VERSION=1.2.0 UNIVERSAL=1 ./build.sh && scripts/make-dmg.sh 1.2.0   # same DMG as a release
```

```
Sources/AgentGauge/
  CodexClient.swift       Codex app-server client and parsing
  ClaudeClient.swift      Claude sign-in status and stats-cache.json
  CommandLineTool.swift   finds and stops the CLIs
  UsageStore.swift        profile list, discovery and refresh
  Models.swift, Views.swift, AgentGaugeApp.swift
Tests/AgentGaugeTests/       tests
scripts/                  make-icon.swift (renders the icon), make-dmg.sh, make-cask.sh
build.sh                  builds and ad-hoc signs the app (env: VERSION, BUILD_NUMBER, UNIVERSAL)
```

### Releasing

Run the **Release** workflow from the repository's **Actions** tab with the branch, tag or commit to build and the
version number. It runs the tests, builds a universal (Apple Silicon + Intel) app and publishes the DMG as release
`v<version>` with a SHA-256 checksum.

For releases that are neither drafts nor pre-releases, it then updates `Casks/agentgauge.rb` in the
`<owner>/homebrew-tap` repository. This needs a `HOMEBREW_TAP_TOKEN` repository secret: a fine-grained token with
**Contents: Read and write** on that repository. Without the secret the step is skipped with a warning.

If you publish builds of your own fork, change `CFBundleIdentifier` in `build.sh` to your own ID.

## License

[MIT](LICENSE)
