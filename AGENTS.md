## このファイルの読み方

- **新しくゲームを作る**と頼まれたら、作成先の指定がない限り Dashboard の Workspace 直下に作る。
  エンジンのリポジトリで依頼を受けても同じ。作成先は `http://127.0.0.1:8790/_api/state` の `workspaceDir` を確認する。
  Dashboard が停止中なら `$FGE_HOME/workspace.json`（通常 `~/.flix_ge/workspace.json`）の `dir` を使う。未設定時の既定は `~/flix-games`。
  版の指定がないときは公開版と手元の新しい方を使う。ライブエディタには 0.137.0 以降が必要。
  Workspace に移動し、未使用の名前で `fge new <名前> --template <テンプレート>` を実行する。
  完了を待って一覧のゲーム名とパスを確認する。登録が漏れた場合はゲーム内で `fge dashboard --no-open` を実行する。
  ゲームの見た目を変更したら、仕上げにゲーム内で `bin/fge render --all` を実行し、
  Dashboard のサムネイル（`build/shots/main.png`、なければ `title.png`）が更新されたことを確認する。
  詳細は `docs/ai-setup.md`。以降は新しいゲームの `AGENTS.md` に従う。
  機能を選ぶときは `bin/fge plugin list brief`（Kit → Feature → Core）の概要で絞り、候補だけ `bin/fge plugin info <名前>` で確認する。
  旧版で使えなければ `bin/fge plugin list`。不足分は guide、API、最後に該当定義を調べる。
- **ゲームを作る・直す**なら、ゲームのフォルダの `AGENTS.md`（engine の `agents-pack` から配られる）を読む。
  このファイルと `docs/engine-dev.md` は engine 自体を直す人向けで、ゲームを作る人には要らない
  （リリース・門・worktree・検証・engine の拡張の決まり）。丸読みしない。
- **engine（このリポジトリ）を直す**なら `docs/engine-dev.md` を読む（Claude Code は `CLAUDE.md` の import で自動で読み込む。
  Gemini・Codex などは自分で開く。スキルは `.agents/skills.json` から `.claude/skills/` を読む）。

## どちらにも要る最小限

日本語で会話してください。途中報告なども含めて、日本語で回答してください。

単語は業界の言葉（カタカナか英語のまま・和語へ言い換えない・造語を作らない）、説明は平易に。
詳しくは `docs/engine-dev.md` の「会話ポリシー」。

`.flix` の名前を探す時は grep の前に `bin/fge refactor search <語>`・`show <Mod.名前>`・`usages <Mod.名前>`
（表は `docs/engine-dev.md` の「.flix の名前を探す」）。早見表は `bin/fge guide <語>` で必要な行だけ引く。
