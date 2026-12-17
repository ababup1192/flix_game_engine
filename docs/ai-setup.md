# Flix_GE setup — instructions for an AI agent

You are an AI agent (Claude Code, the Code tab of the Claude desktop app, Codex, or similar) that can run
commands on the user's computer. The user asked you to set up Flix Game Engine and make a game.
The user may not be an engineer: do every step yourself, explain in one plain sentence what you are about
to do, and talk to them in their own language.

## 1. Check git

The engine needs `git`. Check with `git --version`.

- **macOS**: if git is missing, run `xcode-select --install`. A system dialog opens; ask the user to press
  "Install" and tell you when it has finished (it takes several minutes). Then check again.
- **Windows**: if git is missing, run `winget install --id Git.Git -e`. Windows may ask the user to allow it.
  Open a new shell afterwards so the new PATH is seen.
- **Linux**: install git with the distribution's package manager (ask the user before using `sudo`).

For a game made with the released CLI, install Git and use the prebuilt CLI below. Step 2a downloads the engine and JDK. Building the CLI itself from a source checkout is a separate developer workflow.

## 2. Install the `fge` command

- macOS / Linux:

  ```sh
  curl -fsSL https://github.com/ababup1192/flix_game_engine/releases/latest/download/install.sh | sh
  ```

- Windows (PowerShell):

  ```powershell
  irm https://github.com/ababup1192/flix_game_engine/releases/latest/download/install.ps1 | iex
  ```

It puts one binary at `~/.flix_ge/bin/fge` (Windows: `%USERPROFILE%\.flix_ge\bin\fge.exe`) and does not
change the user's shell settings. **Call it by that absolute path** for the rest of this session.
Ask the user before adding it to their PATH. In PowerShell, keep the executable path in a variable:

```powershell
$fge = Join-Path $env:USERPROFILE '.flix_ge/bin/fge.exe'
& $fge --version
```

In the steps below, run global `fge` commands as `& $fge` in PowerShell or `"$HOME/.flix_ge/bin/fge"` in a POSIX shell. Inside a generated game, use its local `.\bin\fge.cmd` in PowerShell or `./bin/fge` in a POSIX shell.

## 2a. Open the dashboard before asking about the game (required)

Tell the user, in their language, that a browser page will open, the first download
(engine and JDK, about 300 MB) can take several minutes, and they should return to
this chat when it finishes. They do not need to launch an executable, edit PATH,
install another AI app, or pick a template themselves.

Start the following **in the background**. The dashboard is a long-running server;
keep it alive during game creation. Do not wait for the process to exit.

macOS / Linux:

```sh
log="$HOME/.flix_ge/dashboard-setup.log"
nohup "$HOME/.flix_ge/bin/fge" dashboard --setup </dev/null >"$log" 2>&1 &
```

Windows PowerShell:

```powershell
$fge = Join-Path $env:USERPROFILE '.flix_ge/bin/fge.exe'
$log = Join-Path $env:USERPROFILE '.flix_ge/dashboard-setup.log'
Start-Process -FilePath $fge -ArgumentList 'dashboard','--setup' -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError "$log.err"
```

- Read the log for the actual local URL ending in `/?setup=1` (the port may differ from
  8790). If the host cleans up background processes, use its persistent terminal.
  If an older CLI rejects `--setup`, launch `dashboard` without the flag and use its
  printed URL. Tell the user to stay with this chat and ignore Claude-specific buttons.
- Check `/_api/whoami` on that origin for `app: flix-ge-dashboard` and GET the page.
  If the browser didn't open, open that URL or give a clickable link. Verify the screen
  with browser tools if available. Don't claim you saw a window based on HTTP alone.
- Poll `/_api/state` every few seconds while `install.running` is true. Allow at least
  ten minutes. Report progress. If `install.error` is set, inspect the log and fix the
  cause before retrying. Proceed when `newest` is set and templates are available.
  Do not start a second download. Keep the actual link available for the user.
- Confirm setup in chat and ask the question in step 3. Wait for the answer.

## 3. Make the game

1. Ask the user what kind of game they want, unless they already said. One question is enough.
2. Unless the user pins a version, use the newer of the latest release and the newest installed engine. Live editing requires 0.137.0 or newer. With older CLIs, run `fge engines install latest` first and check the version. List the templates: `fge new --list`. Pick the closest one (for example `rpg-starter` for an RPG,
   `retro3d-horror-starter` for 3D horror, `game-starter-3d` for third-person games, `game-starter` for a visual novel or when nothing fits).
3. Use the dashboard state’s `workspaceDir` (default `~/flix-games`). Run `fge new` from that folder with an unused child name. Never overwrite an existing game. Adapt the default path below if needed:

   ```sh
   cd ~/flix-games
   fge new <folder-name> --template <template>
   ```

   If the engine or JDK still needs downloading, creation can take several minutes.
   Use a long timeout (10 minutes) or run it in the background and wait. If the name is rejected, the error
   shows an example with `--name`; follow it.

   **For a visual novel**: create from `game-starter`, then move into the folder and add the novel plugins:

   ```sh
   bin/fge plugin add novel-stage
   # Optional: pure-Flix 2D rigged portraits (no Live2D SDK needed)
   bin/fge plugin add rig2d
   ```

   Connect `Plugin.NovelStage.attachLive(...)` in `Game.app` so the browser live editor attaches automatically.

## 4. Show it to the user

Move into the game folder and **read its `AGENTS.md` now**: from here on, it is the rulebook (commands,
art, tests). Build what the user requested, launch the game and verify that it runs. Show the running game to the user. If a window cannot be shown, explain why and provide a preview. Available commands:

- `bin/fge run` opens the game in a window (Windows PowerShell: `bin\fge.cmd run`).
- For the newly created game, use the running dashboard's game list to start the live editor once. Select 「ライブエディタを開く」 and wait for the Web build to finish. If already running, use 「エディタ起動中 ↗」 to reopen the tab. Keep the dashboard running. Do not reopen an editor the user stopped.
- If browser controls are unavailable, use the verified dashboard origin from step 2a. Find the game by its actual directory in `/_api/state`. If it has a `live` field, POST `{"name":"<registered game name>"}` as JSON to `/_api/live/start` with the same Origin header. Poll that game's `live` state until `busy` clears. Check `error` before sharing `live.url`. Allow several minutes for the first build.
- In a trusted game session the parent Stop hook requests a rebuild after successful checks. For edits in a session without the game's hooks, use 「Web ビルドを更新」 (or the same POST to `/_api/live/build`) when finished, only if that editor is running. Keep using the same URL. The preview reloads without restarting the editor.
- If the dashboard lacks live controls, use `bin/fge live` separately only if a Web build is available. If a Web build fails, report the error and still show the desktop game.
- `bin/fge render --all` writes screenshots to `build/shots/`. Show one or two to the user.
- Check that the new game appears in the running dashboard’s `/_api/state` games list. Share its dashboard link again.

Tell the user what they can ask for next (change the story, the look, add a stage, publish to the web).

## 5. Tell the user how to continue next time

The game folder has its own agent settings (rules, checks, skills) that load only when the agent is
**started in that folder**. Tell the user to open their AI app in `~/flix-games/<folder-name>` next time
(Claude desktop: Code tab → choose that folder. Codex: open that folder as the project).

## Optional: smaller web builds

`fge export-web` makes a browser version. With `ffmpeg` and `cwebp` installed it compresses sound and
images; without them it still works and the files are just larger.
macOS: `brew install ffmpeg webp` (if Homebrew is there). Windows: `winget install ffmpeg`.
Ask the user before installing.

## Optional: develop a multiplayer server

For a client/server game, the engine repository includes `examples/netplay-demo` with a Flix server, a client and shared game rules. A game created by `fge new` only has this server layout if its template supplies it.

In an engine checkout, run `.\bin\fge.cmd server --help` (PowerShell) or `./bin/fge server --help` (macOS/Linux) from the repository root. If it lists `build` and `run`, follow `examples/netplay-demo/README.md` to prepare the matching engine version, then run:

```powershell
.\bin\fge.cmd server run --dir examples/netplay-demo
```

`run` builds and starts the server. Use `server build` with the same directory to produce `server/artifact/server.jar` for deployment. Check the running server at `http://127.0.0.1:8080/health`.

If the CLI does not list these commands, check the README from the same engine revision before choosing a build command. On Windows, a fresh **source checkout** can build its CLI on first use with the Go version in `go/go.mod`; the released CLI is already compiled.
