# Cooking Done Plugin

**A microwave ding for OpenAI Codex and Claude Code.** Cooking Done Plugin plays a task completion sound once when a local coding turn takes **30 seconds or longer**.

## Quick install

Choose [Codex](#codex) or [Claude Code](#claude-code) and paste the command for your OS. The installer downloads and verifies the right bundle for your machine. No Python or Go required.

### Codex

Use the Codex CLI or the ChatGPT desktop app.

**macOS, Linux, or WSL**

```sh
curl -fsSL https://raw.githubusercontent.com/mesutfd/cooking-done-plugin/main/install.sh | sh -s -- codex
```

**Windows PowerShell**

```powershell
& ([ScriptBlock]::Create((Invoke-RestMethod 'https://raw.githubusercontent.com/mesutfd/cooking-done-plugin/main/install.ps1'))) codex
```

If the installer opens a plugin page in the ChatGPT app, click **Install**. Then reopen Codex and trust both CookingDone hooks, **UserPromptSubmit** and **Stop**.

- **CLI** — Look for **Hooks need review** on startup or run `/hooks`.
- **ChatGPT desktop app** — Open **Settings → Hooks**.

### Claude Code

Install the Claude Code CLI first. The same setup enables the plugin in Claude Desktop’s local Code sessions. [Get the Claude Code CLI](https://code.claude.com/docs/en/setup)

**macOS, Linux, or WSL**

```sh
curl -fsSL https://raw.githubusercontent.com/mesutfd/cooking-done-plugin/main/install.sh | sh -s -- claude
```

**Windows PowerShell**

```powershell
& ([ScriptBlock]::Create((Invoke-RestMethod 'https://raw.githubusercontent.com/mesutfd/cooking-done-plugin/main/install.ps1'))) claude
```

Start a new Claude Code session. In Claude Desktop, open the **Code** tab and choose a **Local** session. Accept workspace trust if prompted.

## Use and test

Run a local coding turn that takes at least 30 seconds. The ding plays automatically when the turn ends. [Hear the microwave sound](plugins/cooking-done/assets/microwave.wav?raw=1)

To test the sound right away, open a terminal in the folder printed as **CookingDone files** by the installer, or in the folder where you extracted the ZIP.

**Windows PowerShell or Command Prompt**

```powershell
.\plugins\cooking-done\hooks\cooking-done.exe --test-sound
```

**macOS, Linux, or WSL**

```sh
./plugins/cooking-done/hooks/cooking-done --test-sound
```

Windows uses its built-in WAV playback API. macOS uses `afplay`. Linux uses an available WAV player such as `pw-play`, `paplay`, or `aplay`. WSL can also use Windows audio when Windows interop is enabled.

## Download

Choose the ZIP for the machine that runs your coding session.

| Platform | Intel or AMD (x64) | ARM64 |
| --- | --- | --- |
| Windows | [Windows x64](dist/cooking-done-0.4.0-windows-amd64.zip?raw=1) | [Windows ARM64](dist/cooking-done-0.4.0-windows-arm64.zip?raw=1) |
| macOS | [Intel Mac](dist/cooking-done-0.4.0-macos-amd64.zip?raw=1) | [Apple Silicon](dist/cooking-done-0.4.0-macos-arm64.zip?raw=1) |
| Linux or WSL | [Linux x64](dist/cooking-done-0.4.0-linux-amd64.zip?raw=1) | [Linux ARM64](dist/cooking-done-0.4.0-linux-arm64.zip?raw=1) |

## Manual install

Extract the ZIP to a folder you can keep. The folder should contain the `plugins` directory and the hidden marketplace directories. Run the setup commands from that folder.

### ChatGPT desktop app

1. Switch to **Codex** and open the extracted folder as a local project.
2. Open **Plugins**, select the **CookingDone** marketplace, and install **CookingDone**. Restart the app once if the marketplace is missing.
3. Choose **Review hooks** in the composer or open **Settings → Hooks**. Review, trust, and enable CookingDone’s **UserPromptSubmit** and **Stop** hooks.

On Windows, you can open the local plugin page directly from PowerShell in the extracted folder. This route works with the desktop app alone. [Local marketplace setup](https://developers.openai.com/plugins/build/plugins#build-your-own-curated-plugin-list), [Desktop plugin links](https://learn.chatgpt.com/docs/app/commands#local-plugin)

```powershell
$marketplace = (Resolve-Path '.agents/plugins/marketplace.json').Path
$encodedPath = [Uri]::EscapeDataString($marketplace)
Start-Process "codex://plugins/cooking-done?marketplacePath=$encodedPath"
```

### Codex CLI

```sh
codex plugin marketplace add .
codex plugin add cooking-done@cooking-done-local
```

Reopen Codex. At **Hooks need review**, review and trust CookingDone’s **UserPromptSubmit** and **Stop** hooks. You can also inspect their status with `/hooks`.

### Claude Code and Claude Desktop

Install and enable the plugin for your user account with one command.

```sh
claude plugin install cooking-done --marketplace ./
```

Start a new Claude Code session. In Claude Desktop, open the **Code** tab and choose a **Local** environment. Accept the workspace trust prompt if shown. Claude Desktop reads the user-scoped plugin installation from the same machine. On Windows, choose a native local Code session because Claude Desktop’s WSL session type skips plugins. [Claude Code plugin installation](https://code.claude.com/docs/en/plugins/install), [Claude Desktop plugin support](https://code.claude.com/docs/en/desktop#install-plugins)

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Codex shows **hook approval required** after an update | Reopen Codex and trust both CookingDone hooks in the startup review. Codex CLI 0.171.0 can show stale trust in a running thread. Launch `codex --no-daemon` if you need to bring up the startup review. |
| `No such file or directory (os error 2)` after an update | Finish active turns before updating. An upgrade can remove the version an in-flight turn still uses. Reopen Codex after installing. |
| A long turn finishes quietly | Run the sound test, check the default audio device, and confirm the plugin is enabled in a local coding session. On Linux, check that a supported WAV player is available. |
| Codex plays two completion sounds | The Codex CLI’s built-in notification is controlled separately by `tui.notifications`. |

## Update or uninstall

To update, finish active turns, quit the client, and run the same quick install command again. If you installed manually, extract the new bundle into the same marketplace folder. For a manual Codex CLI update, run `codex plugin add cooking-done@cooking-done-local` again. Reopen the client and review the updated hooks if prompted.

To uninstall, run the command for your client, or remove **CookingDone** in the desktop app’s plugin manager.

```sh
codex plugin remove cooking-done@cooking-done-local
claude plugin uninstall cooking-done@cooking-done-local
```

## How it works

The `UserPromptSubmit` hook starts a local timer. The `Stop` hook removes that timer and plays the WAV on the machine running the session if the turn reached 30 seconds. Timer files store a name derived from a session or turn ID and a file timestamp. Prompt text stays out of the timer data. [Codex hooks](https://learn.chatgpt.com/docs/hooks), [Claude plugin features by surface](https://claude.com/docs/plugins/platform-support)

## Build from source

With Go 1.26 and `zip` installed, run the tests and build all six installable bundles into `dist`.

```sh
go test ./...
sh scripts/build-bundles.sh
```

The packaged plugin has been exercised in Codex CLI and Claude Code on Linux. Windows x64 hook playback has been verified under Wine. Native Windows and macOS desktop playback still need live verification.

## Audio credit

The microwave recording is **Microwave (finished)** by **Braxen**. The original recording is released under CC0 on Freesound. [Original recording and license](https://freesound.org/people/Braxen/sounds/345489/)
