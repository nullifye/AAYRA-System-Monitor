# AAYRA

**A tiny menu bar system monitor for macOS, with optional AI coding-agent usage.** Choose a spinning turbine or a CPU gauge meter for the menu bar. Click it for a dashboard of CPU, storage, memory, battery and network, or open the separate Agent Usage panel to check your coding agents. Click any card for the full details.

Native Swift and SwiftUI · Apple Silicon · macOS 15 or later

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/hero-dark.png">
  <img alt="The AAYRA panel with the Battery details open beside it" src="docs/screenshots/hero-light.png">
</picture>

## Highlights

- 🌀 **[Two menu bar icon styles](#menu-bar-icons).** Choose **Turbine** or **CPU gauge** in Settings → Menu Bar → Animation style. The turbine spins with CPU load; the gauge needle sweeps from left (0%) through up (50%) to right (100%). Turn animation off to park the gauge at 25%. The optional CPU percentage label is a separate setting, and live ↑/↓ network speed can have its own menu bar item.
- 🗂 **Floating dashboard.** Cards float under the menu bar like Notification Center, on Liquid Glass in macOS 26 and later. Each card shows one big number with a bar or live chart.
- 🔎 **Details on click.** Click a card and a two-column detail panel opens beside it, on whichever side has room. The numbers update live, and you can select and copy any value. Header buttons jump straight to the right place: **Manage Storage…**, **Battery Settings…**, **Wi-Fi/Network Settings…** or **Activity Monitor**.
- 📈 **An hour of history.** The CPU, GPU and Network detail charts switch between the last **1 minute, 10 minutes or 1 hour**, with peak and average for the chosen range. History is recorded in the background, even while the panel is closed; GPU history starts when its card is enabled.
- 🔋 **Deep battery info.** Health and condition (matching System Settings), cycles, full-charge vs design capacity, live watts, voltage and current, per-cell voltages, adapter, and lifetime records (temperature range, peak currents, operating hours). It also shows who assembled the pack and who made the cells (e.g. Sunwoda / ATL), plus the estimated manufacture date and age. If the battery keeps draining while AC is connected, AAYRA points it out and shows whether the adapter may be underpowered or the cause is unknown. Optional alerts for AC drain and sustained battery heat are in Settings → Alerts.
- 💾 **Storage and SSD health.** Live disk read/write speed with a chart. NVMe SMART data: health %, spare capacity, temperature, power-on hours, unsafe shutdowns, media errors, and total data written and read. External drives, disk images and network shares are listed too, with free space, how they're connected (USB, Thunderbolt…) and an eject button.
- 🧠 **CPU and memory.** Usage history, per-core load grouped by Performance and Efficiency cores, chip and cache details, thermal state, and top processes by CPU and by memory. Helper processes are added up under their app's real name (e.g. *Visual Studio Code · 16*), like Activity Monitor. Memory shows app / wired / compressed / cached, pressure and swap.
- 🎮 **GPU.** Live GPU load with 1m / 10m / 1h history, split into renderer (pixels) and tiler (geometry) work, plus the unified memory the GPU is using and allocated, its share of system RAM, core count, GPU restarts and system thermal state. Read from the graphics driver, no admin rights needed. The card is off by default; turn it on in Settings → Sections.
- 🌐 **Network.** Live ↓/↑ speed chart, Wi-Fi name, signal, noise and SNR, channel and band, standard, security, local and public IP (click to copy), router, DNS and MAC. A **VPN** badge appears while a VPN is connected.
- ✨ **[Agent Usage](#agent-usage) (optional).** A separate panel for 21 coding agents and AI providers: account allowance and reset times, daily tokens by model and type, optional project breakdowns, and context-window usage where available. Pin up to three agent percentages to the menu bar. OpenCode also shows last-response details and cache reuse.
- 🔔 **Optional health alerts.** Get a macOS notification for an SSD SMART warning or when a previously seen VPN connection disappears while the network remains online. Alerts are off by default and rate-limited.
- 🔔 **Optional alerts.** You can turn on macOS notifications for a low battery, the startup disk nearly full, high memory pressure, or the CPU staying above 90% for several minutes. Each alert has its own threshold and is off by default. An alert fires once and waits until things are back to normal before it can fire again. Memory and CPU alerts name the app responsible, and clicking an alert opens the panel.
- 📋 **Diagnostic snapshot.** Export a human-readable `.txt` summary of the current readings from the panel footer for troubleshooting. The save dialog offers separate, initially unchecked choices for IP addresses, serial numbers and process names. Wi-Fi names, MAC addresses, volume names and file paths are never exported; AAYRA does not upload the report or fetch anything for the export. Review the file before sharing it.
- ⚙️ **Settings.** Launch at Login, a keyboard shortcut to open the panel from any app, icon animation, CPU % and network speed in the menu bar, which cards to show, refresh rate (1, 2 or 5 s), temperature unit,, an optional update check (off by default), and an opt-out for the public IP lookup.
- 🪶 **Light.** About 2–4 % CPU while idling in the menu bar, with desktop widgets off.

## Agent Usage

Enable **Settings → Menu Bar → Show Agent Usage**, then click the new sparkle icon. The agent panel is independent of the hardware dashboard and is off by default.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/agents-dark.png">
  <img src="docs/screenshots/agents-light.png" width="394" alt="Agent Usage panel with sample Claude allowance, OpenCode context and cache reuse, and Kilo Code context and daily tokens">
</picture>

*App-rendered screenshots use sample allowances and usage, not personal sessions or account data.*

### What it shows

- **Account allowance:** remaining limits and reset times when the provider reports them, using your existing agent sign-in. Account details can include plans, credits and premium request counts; no separate AAYRA login is needed. OpenRouter, Z.ai and Ollama have no sign-in to reuse, so they use an API key you paste in **Settings → Agent API Keys** (optional). Click an amount on a card to switch every card between **left** and **used**, or a reset to switch between a countdown (`Resets in 4h 12m`) and a clock time (`Resets Wed 4:00 PM`). Both are also in **Show Agents → Options**; menu-bar percentages keep their meaning.
- **Today's tokens:** usage recorded on this Mac, grouped by model and by fresh input, cache read/write, output and reasoning. These are not your account balance or bill, and can miss other devices or pruned logs.
- **By project:** turn on **Show Agents → Options → Show usage by project** for Claude Code, Codex, Copilot, OpenCode, Kilo CLI and DeepSeek Harness. Records without a saved working folder remain unattributed. Folder names are hidden by default.
- **Offline and out-of-date readings:** a check that can't reach the network (right after launch or wake, or with Wi-Fi down) keeps the last numbers, marked **No network connection**, and tries again after 2, 4, 8, 16 and 32 seconds, and at once when macOS reports the connection is back. Such a check doesn't count against the provider's pacing. A **clock** beside an agent's name means its numbers are older than two check intervals (10 minutes for Claude, 4 for the others); hover over it for when they were checked.
- **Context usage:** how full a session's model window is, where saved metadata supports it. Last-response estimates are labelled; unknown capacity shows **—**, not a guessed percentage. Perch AI reports context fill only, not daily tokens or quota.
- **OpenCode details:** the most recent local session's context estimate, last-response model/provider, observation time and token breakdown, plus cache reuse for today and the last response. Cache reuse is the cached share of prompt input, not a billing discount.

**Quota, tokens and context are separate.** OpenCode can show **Quota unavailable** while local tokens, context and cache reuse still work. Its menu-bar percentage remains account allowance remaining; context never substitutes for missing quota. A 429 means the provider is throttling the check, not that your allowance is exhausted.

<details>
<summary>OpenCode details: context, last response and cache reuse</summary>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/agents-opencode-detail-dark.png">
  <img src="docs/screenshots/agents-opencode-detail-light.png" width="680" alt="OpenCode details with sample daily token types, session context estimate, last-response model and provider, and cache reuse">
</picture>

</details>

### Supported agents

| Readings | Agents |
|---|---|
| Account limits and daily local tokens | Claude Code, Codex, GitHub Copilot, OpenCode, Gemini CLI (Google sign-in required for quota) |
| Daily local tokens, plus context where available | Qwen Code, Cline, Roo Code, Kilo Code, Kimi, Pi, Oh My Pi, Cherry Studio, ZCode, DeepSeek Harness (the DeepSeek desktop app and `dsh`) |
| Context fill only | Perch AI |
| Account limits only, through the provider's own CLI | Amp (`amp usage`), Antigravity (`agy usage --json`, read only when you press Refresh) |
| Account limits only, with an API key saved in Settings | OpenRouter, Z.ai (GLM Coding Plan), Ollama |

Claude Code and Codex IDE sessions count when they write to the same local ledgers as their CLIs. ChatGPT Desktop's Codex counts the same way: it runs its own copy of Codex on `~/.codex`, so its sessions land in `~/.codex/sessions` and its limits come from the shared `~/.codex/auth.json` sign-in. Ordinary ChatGPT chats are stored on chatgpt.com and can't be counted. Codex compresses a session to `.jsonl.zst` only after a week without writes, and decompresses it before writing again, so today's count always reads plain files. DeepSeek's desktop app, DeepSeek Harness, counts from its own session logs in `~/.dsh/sessions`, which it compresses as it writes; AAYRA decodes them itself, as macOS has no zstd decoder. It shows tokens and context fill but no account limits, because the app signs in with a DeepSeek account session that AAYRA doesn't open. OpenCode Desktop counts with the OpenCode CLI: its built-in server writes to the same `~/.local/share/opencode/opencode.db`, and when no separate `opencode` is installed, AAYRA asks the desktop app's own bundled CLI for account limits. Claude Desktop counts too: its Code tab writes to `~/.claude/projects`, and Cowork tasks run on this Mac are read from their `audit.jsonl` and session transcripts. Ordinary Desktop chats are stored on claude.ai, not on the Mac, so they can't be counted. Claude's account limits need a Claude Code sign-in (run `claude` once); Claude Desktop's own sign-in is never read. Copilot reads VS Code Chat and agent-host usage logs, including named profiles. Cline, Roo Code and Kilo Code task logs are read from VS Code, Cursor and Windsurf, including named profiles; Kilo CLI is also supported. IDE integrations without timestamped local token records cannot be counted reliably.

### Choose and pin agents

Open the panel's **gear → Show Agents** to tick agents and drag rows into your preferred order. The first five enabled agents get individual cards; the rest share **Other Agents**. The first three agents detected on this Mac, plus Perch when detected, are selected by default. Unticked agents are not read or contacted.

Tap an **eye** to pin up to three percentages to the menu bar, in list order. Account agents show remaining allowance; context agents show context used. Hide all percentages to restore the sparkle icon. See [percentage sources and limitations](docs/agent-percentages.md) and [privacy notes](#privacy-and-notes).

## Command line

`AAYRA --json` prints one reading as JSON and exits, for scripts, shell prompts and other agents. It doesn't open the app, show the panel or contact anything.

```bash
AAYRA=/Applications/AAYRA.app/Contents/MacOS/AAYRA
"$AAYRA" --json                 # system and agents
"$AAYRA" --json agents          # instant: agent allowances only
"$AAYRA" --json system | jq '.system.cpu.usagePercent'
```

To type `aayra` anywhere, link it once: `sudo ln -s /Applications/AAYRA.app/Contents/MacOS/AAYRA /usr/local/bin/aayra`.

- **`system`** samples CPU, GPU, memory, storage, battery and network over about one second.
- **`agents`** prints the allowances the app last checked, as saved in its preferences. Nothing is fetched and no credential is read, so values are only as fresh as the app's last check: open the Agent Usage panel, or pin an agent to the menu bar, to keep them current. Each agent has `checkedAt`, `ageSeconds`, and `stale` (older than two check intervals: 10 minutes for Claude, 4 for the others). Windows that have reset are left out.
- The output names its format (`"schema": "aayra.snapshot.v1"`). Keys are stable (`claude`, `codex`, `copilot`, `opencode`, `gemini`, `amp`, `antigravity`, `openrouter`, `zai`, `ollama`); a value with no current reading is left out, never shown as 0. Percentages have one decimal, and `usedPercent` is always `100 − remainingPercent`.
- Like the diagnostic export, it leaves out IP and MAC addresses, the Wi-Fi name, serial numbers, volume names, process names and project folders. Local daily token counts aren't included, since counting them means scanning the agents' logs.
- Exit codes: **0** printed, **2** invalid arguments, **4** only `agents` was asked for and nothing is saved yet (the empty envelope still prints).

## Install

### With Homebrew

```bash
brew tap nullifye/aayra https://github.com/nullifye/AAYRA-System-Monitor
brew install --cask nullifye/aayra/aayra
```

Using the full name (`nullifye/aayra/aayra`) tells Homebrew to trust just this cask, as Homebrew 6 and later require for third-party taps. To install with the short name `brew install --cask aayra`, run `brew trust --cask nullifye/aayra/aayra` once first.

The cask removes the quarantine flag for you, so AAYRA opens straight away. Update it with `brew upgrade --cask aayra`. Remove it with `brew uninstall --cask aayra`, or add `--zap` to delete its settings too.

### Manually

1. Download **`AAYRA-<version>.zip`** from the [Releases](../../releases) page, or from the artifacts of the latest [Build](../../actions/workflows/ci.yml) run.
2. Unzip it and drag **AAYRA.app** into **Applications**.
3. **Take it out of quarantine.** AAYRA is ad-hoc signed, not notarized by Apple, so macOS blocks it when it comes from the internet. You'll see something like *"Apple could not verify 'AAYRA' is free of malware"* or *"AAYRA is damaged and can't be opened"*. Open **Terminal** and run:

   ```bash
   xattr -dr com.apple.quarantine /Applications/AAYRA.app
   ```

   This removes the "downloaded from the internet" flag from the app and everything inside it. You only need to do it once per download.

   Prefer not to use Terminal? Try to open AAYRA once, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the AAYRA message.
4. Open AAYRA. The monitor icon appears in the menu bar (a turbine by default; there's no Dock icon). Choose **CPU gauge** in Settings → Menu Bar → Animation style if you prefer a meter. The first time the panel opens, macOS asks for Location Services access, which it requires before revealing the Wi-Fi name.

If you'd rather not run a downloaded app at all, [build it from source](#build-from-source). It takes about a minute.

## Screenshots

### Dashboard

| Light | Dark |
|:---:|:---:|
| <img src="docs/screenshots/panel-light.png" width="360" alt="Dashboard, light mode"> | <img src="docs/screenshots/panel-dark.png" width="360" alt="Dashboard, dark mode"> |

### Detail panels

| CPU | Memory |
|:---:|:---:|
| <img src="docs/screenshots/detail-cpu-dark.png" alt="CPU details: usage chart with a 1m / 10m / 1h range, average and peak, per-core load by cluster, chip, system and top apps"> | <img src="docs/screenshots/detail-memory-light.png" alt="Memory details: usage breakdown, hardware, pressure and swap, activity and top processes"> |
| **Storage** | **Network** |
| <img src="docs/screenshots/detail-storage-dark.png" alt="Storage details: space, live disk activity, lifetime I/O, drive, SSD health, volume and other volumes"> | <img src="docs/screenshots/detail-network-light.png" alt="Network details: traffic chart with a 1m / 10m / 1h range, connection and VPN status, Wi-Fi and addresses"> |

### Menu bar icons

Choose a style in **Settings → Menu Bar → Animation style**.

| CPU gauge meter | Turbine (default) |
|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/cpu-gauge-dark.png"><img src="docs/screenshots/cpu-gauge-light.png" width="340" alt="CPU gauge at 0, 25, 50, 75 and 100 percent"></picture> | <img src="docs/screenshots/spinner.png" width="340" alt="Turbine frames: sharp on top, motion-blurred below"> |
| The needle follows CPU load: **left at 0%**, **up at 50%**, **right at 100%**, with every position in between. | Spins faster as CPU load rises, with motion blur above **80%**. The preview shows sharp and blurred frames. |

- **Animate icon:** turn off to park the gauge at **25%** or stop the turbine.
- **Show CPU percentage:** controls the numeric label independently of icon animation.
- **Reduce Motion:** stops the turbine and removes smooth gauge animation; the gauge still updates to the current CPU reading.

Both are template icons that follow light, dark and tinted menu bars.

> These saved previews were rendered from the app. In the real app the cards are Liquid Glass over your wallpaper. Personal identifiers in the hardware previews are replaced with placeholders; Agent Usage previews use sample data. The screenshot helper has since been removed from the source.

## Using it

| Action | How |
|---|---|
| Open the dashboard | Click the monitor icon in the menu bar, or press **⌥⌘M** from any app (changeable in Settings) |
| Use the CPU gauge meter | Settings → Menu Bar → Animation style → CPU gauge |
| Show details | Click any card. Click it again, or anywhere else, to close |
| Copy an IP address | Click it (it turns bold for a moment) |
| See an app's processes | Click an app in Top Processes (CPU or Memory) to expand it |
| Change a chart's time range | Use the **1m / 10m / 1h** switch above the CPU and Network charts |
| Turn on alerts | Settings → Alerts (each one is off until you turn it on) |
| Enable Agent Usage | Settings → Menu Bar → Show Agent Usage, then click the sparkle icon |
| Choose or pin agents | Agent Usage → gear → Show Agents; tick agents, drag to reorder, tap an eye to pin percentages |
| Show tokens by project | Show Agents → Options → Show usage by project |
| Show allowance used, or reset clock times | Click an amount or a reset on an agent card, or Show Agents → Options |
| Export diagnostics | Share button in the panel footer; choose any sensitive details explicitly in the save dialog |
| Readings as JSON for scripts | `AAYRA.app/Contents/MacOS/AAYRA --json [system] [agents]`; see [Command line](#command-line) |
| Settings | Gear button in the footer, ⌘, or right-click the monitor icon |
| Close | Click outside, press Esc, or click the monitor icon |
| Quit | Power button in the footer, ⌘Q, or right-click the monitor icon |

For agent setup and controls, see [Agent Usage](#agent-usage). Percentage meanings, warning colors and unavailable readings are explained in [agent percentage sources and limitations](docs/agent-percentages.md).

## Build from source

Needs Xcode 26 or later (for the macOS 26 SDK) on an Apple Silicon Mac.

```bash
git clone <this repo> && cd AAYRA
./build-app.sh --open      # builds AAYRA.app here and launches it
```

An app you build yourself isn't quarantined, so the `xattr` step isn't needed. Move `AAYRA.app` to `/Applications` before turning on Launch at Login. The app icon is drawn in code. To change it, edit `scripts/make-icon.swift` and run `swift scripts/make-icon.swift`.

### Debug diagnostics

The `--dump` diagnostic command is guarded by `#if DEBUG` and compiled out of release builds. The CPU gauge itself is available in both debug and release builds. Screenshot generation (`--render`) is no longer included; the saved README images remain in `docs/screenshots`.

```bash
swift build
BIN="$(swift build --show-bin-path)/AAYRA"
"$BIN" --dump              # print one round of readings, to compare with system tools
```

`AAYRA.app/Contents/MacOS/AAYRA --show-panel` launches the release app with the panel open.

### Formatting

Code style is defined in `.swift-format`: 4-space indents and lines up to 130 characters. CI rejects code that doesn't match. To fix formatting before you commit:

```bash
swift format format --in-place --recursive Sources Tests
```

### Tests

```bash
swift test
```

The tests in `Tests/AAYRATests` cover the parts that turn raw system data into what you see:
- battery manufacture-date decoding, pack-assembler lookup and cell-maker parsing;
- size, rate and time formats;
- version comparison for the update check;
- process naming, Wi-Fi signal quality and keyboard-shortcut choices;
- the alert rules (thresholds, how long a condition must last, re-arming and cooldowns), driven with simulated time;
- the hour of chart history (trimming, bucket averages, gaps, and buckets that stay put as time moves);
- agent token parsing, cache breakdowns, project attribution, context estimates, quota/reset handling and menu-bar percentage semantics.

They use Swift Testing and finish in under a second.

### Project layout

| Folder | What's there |
|---|---|
| `Sources/AAYRA/Providers` | System readings and read-only agent token/context adapters, plus provider allowance checks |
| `Sources/AAYRA/Views/Sections` | One file per section (CPU, GPU, Storage, Memory, Battery, Network), each with its card and its detail panel |
| `Sources/AAYRA/Views/Panel` | The floating panel and its header and footer |
| `Sources/AAYRA/Views/Detail` | Building blocks shared by all detail panels |
| `Sources/AAYRA/Views` | Shared components, Settings, Agent Usage, turbine and CPU gauge frames |
| `Sources/CNVMe` | Small C helper for NVMe SMART data |

## Continuous integration

GitHub Actions ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs for every push and pull request. The workflow is read-only; only the release job can write.

- **`build`** (macOS 26 runner):
  - checks formatting against `.swift-format`;
  - runs the unit tests;
  - builds the release app with `./build-app.sh` and reports its size in the run summary;
  - keeps `AAYRA-<version>.zip` as a downloadable artifact.

  If any step fails, nothing is released.
- **`release`** (Linux runner, version tags only): checks that the tag matches the version in `Resources/Info.plist`, then publishes a GitHub Release with the zip from `build`.
- **To release:** set the version in `Resources/Info.plist`, commit, then push a matching tag.

  ```bash
  git tag -a v1.13 -m "AAYRA 1.13" && git push origin v1.13
  ```
- **Homebrew:** once CI has published the release, point the cask at it, then commit and push:

  ```bash
  scripts/update-cask.sh            # reads the version from Info.plist, downloads the zip, writes its SHA-256
  git commit -m "Homebrew cask: AAYRA 1.13" Casks/aayra.rb && git push
  ```

## Privacy and notes

- **Network use.** Outside the optional Agent Usage panel described below, AAYRA makes these requests:
  - **Public IP lookup** at `https://api.ipify.org`. It runs when the panel opens, is cached for 5 minutes, and can be turned off in Settings → Privacy.
  - **Update check** at `https://api.github.com` (this repo's latest release). It's **off by default**: it runs only if you click **Check Now** or turn on **Check for updates automatically** (then at most once a day). It sends nothing about you or your Mac, and never downloads or installs anything. When a newer version exists, a badge appears in the panel footer linking to the release page.
- **Agent Usage.** This separate menu-bar item is off by default. When its panel is open, AAYRA reads existing access tokens only in memory: Claude Code's macOS Keychain (or legacy credential file), Codex's `~/.codex/auth.json`, OpenCode Go's `~/.local/share/opencode/auth.json`, an existing Copilot/GitHub token from the environment or `gh auth token`, and an unexpired Gemini CLI access token from `~/.gemini/oauth_creds.json`. It sends each only to its own fixed usage endpoint (`api.anthropic.com`, `chatgpt.com`, `opencode.ai`, `api.github.com`, `cloudcode-pa.googleapis.com`) at most once every five minutes for Claude and every two minutes for the others, however often the panel is opened or refreshed (this pacing survives relaunches). On HTTP 429 it backs off, keeps showing the last good numbers marked with when they were checked, and for Codex uses a recent local rate-limit snapshot when one exists. A request that fails before reaching the provider (no connection or DNS) isn't counted toward that pacing; it is retried up to five times within about a minute, and when the connection returns, only for agents that are shown (panel open) or pinned (panel closed). Only those percentages, reset times and pacing dates are kept in AAYRA's preferences; tokens never are. Claude’s Keychain may prompt. A generic GitHub token may lack Copilot permission; in that case Copilot stays unavailable. No tokens are saved, logged, or refreshed by AAYRA; expired credentials require signing in through the provider app. Locally observed token totals come only from files the agents already write on this Mac: Claude Code, Claude Desktop Cowork sessions (`~/Library/Application Support/Claude/local-agent-mode-sessions`, and `Claude-3p`; only `audit.jsonl` and the session transcript, never uploads or outputs), Codex, Qwen Code, Pi and Oh My Pi JSONL; Gemini CLI chat recordings; VS Code Copilot Chat session logs and agent-host usage logs (including named profiles); Cline, Roo Code and Kilo Code task logs (VS Code, Cursor and Windsurf, including named profiles) and the Cline CLI; Kimi `wire.jsonl`; Cherry Studio agent transcripts; DeepSeek Harness session logs (`~/.dsh/sessions`, or `$DSH_HOME`), which are zstd-compressed and decoded in memory by AAYRA's own decoder (its DeepSeek sign-in in `.credentials.yaml` is never opened); and OpenCode, Kilo CLI and ZCode SQLite databases opened read-only. Records without their own timestamp are skipped rather than dated by file time. Only counts, model names and (for Claude Code, Codex, Copilot, OpenCode, Kilo CLI and DeepSeek Harness) working-folder paths are kept, in memory; session text is not retained or sent. Usage by project is off by default (Show Agents → Options) so folder names don't appear in screenshots. Agents unticked with the panel's gear button are not read, and their account endpoints are not contacted. Tools that keep only running per-session totals (Goose, Factory Droid, Hermes), compressed or server-side history (Zed, OpenClaw), or no token data (Crush) are not supported, because a reliable "today" count can't be derived from them. With no Codex OAuth token, AAYRA also scans a recent session file for rate-limit events. With no OpenCode Go key, it may invoke the installed OpenCode CLI's experimental limits API (or, without one, the copy bundled with OpenCode Desktop). It never derives account quota from local token totals or OpenCode's estimated local spend. When an agent records how many tokens are in the current window but not how big the window is, AAYRA looks the model up in a bundled capacity table — a folded, DEFLATE-compressed snapshot of the [Oh My Pi model catalog](https://github.com/can1357/oh-my-pi/blob/main/packages/catalog/src/models.json) (31 KB on disk, `scripts/make-context-models.py` rebuilds it) — and labels the result an estimate; a model it doesn't list shows — rather than a guess. While the panel is closed, only agents selected with the eye control for menu-bar percentages refresh (every two minutes, with the same provider pacing); bounded context metadata may be read for pinned context agents, but daily token totals are not rescanned in the background. The Perch card reads only the context snapshots the Perch CLI writes under `~/.perch/threads` (or `$PERCH_CLI_STATE_DIR`): token counts, the model label, the context categories and the thread's own last objective, kept in memory. It makes no network request, reads no Perch credential, and spends no Perch tokens; message text is not retained.
- **More agent providers.** These are off until you tick them in Show Agents, and follow the same pacing (every two minutes, 429 backoff, offline retries). No local token totals are read for them.
  - **Amp** and **Antigravity:** AAYRA runs the tool's own command (`amp usage`; `agy usage --json`) with its usual sign-in, and never reads either tool's credentials. Amp's "Signed in as" address is ignored. Google asks apps not to poll Antigravity, so `agy` runs only when you press the panel's Refresh button (or once after launch when nothing is known yet); the panel's two-minute timer and menu-bar refreshes reuse the last reading.
  - **OpenRouter, Z.ai and Ollama:** unlike the agents above, these need an API key that you paste in **Settings → Agent API Keys**. AAYRA saves it in its own Keychain item (service `com.raf.aayra.agent-keys`, this Mac only, readable while unlocked) and sends it only to that provider's usage endpoint: `openrouter.ai/api/v1/key` (plus `/api/v1/credits` for a management key), `api.z.ai/api/monitor/usage/quota/limit`, `ollama.com/api/balance`. Keys are never shown again, logged, exported by `--json` or included in diagnostics. **Remove** in Settings deletes the Keychain item and the saved numbers; you can also delete it in Keychain Access. Because AAYRA is ad-hoc signed, macOS may ask once after each update whether AAYRA may read its own key; choose **Always Allow**. A refused key shows "API key rejected".
- **Wi-Fi name.** macOS only reveals the Wi-Fi name to apps with Location Services access, so AAYRA asks once. Nothing is recorded or sent.
- **No CPU temperature.** Apple Silicon only exposes it through private APIs. Battery and SSD temperatures are shown.
- **Battery health** is read from `system_profiler`, so it matches System Settings. The pack assembler comes from the serial-number prefix, and the cell maker from the battery's own manufacturer data.
- **CPU cost.** Each turbine frame makes macOS re-snapshot the menu bar item, so the frame rate is capped at 4–15 fps.

## Versions

- **1.13.** Desktop apps: Claude counts Claude Desktop Cowork sessions as well as Claude Code, and when only Claude Desktop is installed it says that limits need a one-time `claude` sign-in. New DeepSeek Harness card (the DeepSeek desktop app and its `dsh` CLI, with its logo): today's tokens by model and project, and context fill, read from its zstd-compressed session logs with AAYRA's own decoder. OpenCode Desktop's bundled CLI is used for OpenCode account limits when no separate `opencode` is installed. ChatGPT Desktop's Codex and OpenCode Desktop sessions were already counted, as they write to the same files as their CLIs; the README now says so.
- **1.12.** Five more providers in Agent Usage: Amp and Antigravity through their own CLIs (Antigravity only when you press Refresh), and OpenRouter, Z.ai and Ollama with an optional API key saved in Settings → Agent API Keys and kept in AAYRA's own Keychain item. Click an amount to switch every card between left and used, or a reset to switch between a countdown and a clock time. `AAYRA --json` prints system and agent readings for scripts. Checks that fail for lack of a connection are retried shortly and when the network returns, and out-of-date numbers get a small clock mark. Codex windows are named by their real length, so a Free plan's 30-day window is no longer called "5-hour". SSD health no longer warns when available spare sits exactly at the drive's threshold.
- **1.11.** More complete IDE usage tracking: VS Code Copilot agent-host logs and named profiles, resolved Copilot model names, and large Claude transcripts. Kilo Code now reads usage across database layouts, includes cache and project breakdowns, and skips aborted or pending responses for context estimates. OpenCode adds session-context estimates, last-response details and cache reuse, kept separate from account quota. Expanded Agent Usage and CPU gauge documentation with light/dark previews. Removed screenshot-generation helpers from the source.
- **1.10.** A CPU gauge joins the turbine as a menu-bar icon style: a half-circle meter whose needle points left at 0 %, up at 50 % and right at 100 %, chosen in Settings → Menu Bar → Animation style. Turning animation off parks the gauge needle at 25 %. Settings for icon animation and CPU percentage visibility are decoupled.
- **1.9.** Agent percentages in the menu bar: pick up to three agents with the eye control in Show Agents, and their remaining allowance or context use replaces the sparkle. Context-fill readings for local agents, resolved against a bundled model-capacity table that now ships compressed at 31 KB instead of 227 KB. Cards show the first five agents individually and the rest under Other Agents, in the order you drag them. Real 64×64 logos for all 15 agents. Reset times now handle millisecond timestamps and date-only Copilot dates correctly, and every provider applies the same 35-day sanity bound. The CPU detail view splits each core into user and system time.
- **1.8.** Optional Agent Usage panel with its own menu-bar icon: account limits for Claude Code, Codex, GitHub Copilot and OpenCode, and today's local token counts for 15 agents (adding Gemini CLI, Qwen Code, Cline, Roo Code, Kilo Code, Kimi, Pi, Oh My Pi, Cherry Studio, ZCode and Perch's context fill). Choose agents with the gear button; the first three found on this Mac are shown by default and unticked agents aren't read. Click a card for usage by model, by token type and, optionally, by project, plus plans, Claude usage credits, Codex feature limits and Copilot premium request counts. Account checks are paced (5 min for Claude, 2 min for others) and keep the last good numbers when a service is busy.
- **1.7.** Optional SSD SMART, sustained battery heat and VPN-disconnect alerts. Privacy-scrubbed diagnostic snapshot export with explicit opt-ins for IP addresses, serial numbers and process names. GPU detail charts now offer 1m / 10m / 1h history, average and peak, plus memory share and system thermal state. Menu-bar CPU text stays steady as the percentage changes.
- **1.6.** CPU and Network charts with 1m / 10m / 1h history. Optional alerts for low battery, nearly-full disk, high memory pressure and long CPU load. CI split into build and release jobs, with a format check. The CPU detail panel uses about half the CPU it did while open.
- **1.5.** Install with Homebrew (`brew install --cask nullifye/aayra/aayra`). The panel and Settings window open without taking focus from the app you're using, and switching apps closes the panel.
- **1.4.** Optional update check against GitHub Releases (off by default). GPU card and detail panel (off by default). External drives and other volumes in Storage, with eject. Global keyboard shortcut (⌥⌘M by default) to open the panel. Top Processes rows expand to show an app's individual processes (one at a time). Detail panels respond to the first click and scroll when taller than the screen.
- **1.3.** Quick-action buttons in detail panels (Manage Storage, Battery and Wi-Fi settings, Activity Monitor), processes grouped under their app's real name, live disk read/write speed, VPN indicator, optional network speed in the menu bar, author and links in Settings, scrolling detail panels on small screens, and charts and background refreshes that follow the refresh-rate setting.
- **1.2.** Floating dashboard with big numbers, click-to-open detail panels, Settings window, SSD SMART health, deep battery details, redesigned per-core view, Control Center–style visuals.

### Desktop widgets

Desktop widgets are off on a fresh install. Open **AAYRA Settings → Desktop Widgets**
and turn on **Show Widgets on Desktop**. The first time, a single AAYRA overview appears.
Turn the switch off to close all widgets without losing your layout. When enabled,
AAYRA restores the widgets on launch. Enable **Launch at Login** to restore them
automatically after restarting your Mac and signing in. The helper can keep running when you
close the menu bar app. No Apple Account is required.

Right-click any widget or use
its gear menu and choose **Add Widget**. Each type has one independent tile. Choose
**Remove Widget** to close one. Removing the last tile brings back the overview.
Use **Quit AAYRA Widget** to close them all. The helper follows AAYRA’s refresh
interval for live usage. Battery and storage sample every ten seconds.

Developers can still build the helper separately with `./build-widget.sh --open`.
The regular `./build-app.sh` build includes the helper in AAYRA.app.

- **AAYRA** shows CPU and memory. Medium adds network speeds. Large adds GPU, storage,
  battery when available, disk speeds and a minute of CPU history.
- **CPU**, **GPU**, **Memory**, **Storage**, **Network** and **Battery** show dedicated
  readings with more detail at larger sizes.
- **AI Usage** totals today's locally recorded tokens and lists selected agents with usage.
  Hover over an agent for model names. Selecting **Codex** also shows its remaining limits when available
  from recent local session logs. AI Usage checks local files about once a minute
  while open. It does not fetch account data or require API keys.

Drag a header to move a tile. Choose **Gear → Style → Edit Widget** to resize, then click the checkmark. You can also right-click to choose a size.
Each position and size is saved independently. Widgets run outside the macOS Edit Widgets gallery.

**Manage Widgets** opens a checklist. Show controls visibility and Combine puts selected
widgets into one scrollable summary. Use **Combine All Widgets** or **Separate All Widgets**
in the gear menu to switch the whole layout. The combined tile has its own size and look.

**AI Agents → Follow AAYRA’s agent selection** is on by default. Change the agent
checkboxes in AAYRA and the widget follows for agents with local token records. Turn
this off to restore your separate widget list. Unchecking Codex hides its limits.
The widget reads the installed app’s saved settings even while AAYRA is closed.
Agent order, used versus remaining quota, reset time format and battery temperature
unit also follow AAYRA. The overview follows Settings → Sections. Individual tiles,
grouping and appearance remain under widget control. Widget edits stay local.

Choose **This Widget** or **All Widgets** under **Gear → Style** to set meter style, accent or
whether to keep colors when inactive. A global change replaces individual overrides for
that setting. **Apply This Look to All** copies all three. **Use Global Settings** clears
one tile’s overrides. Bars, rings and numbers apply to percentage meters.
Active widgets follow macOS Light, Dark and Auto appearance. Inactive widgets use a charcoal background with muted monochrome text unless **Keep Color When Inactive** is enabled. The default
**Color → System Accent** follows the Mac’s accent color. Custom colors stay selected.
Automatic color returns when you hover over or edit a widget or reveal the desktop.
When windows slide back into view, widgets return to charcoal even if Finder stays active.
