## このファイルの読み方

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
