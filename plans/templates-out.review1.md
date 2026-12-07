# templates-out 第 1 版のレビュー（1 回目・2026-12-06）

対象: plans/templates-out.md（第 1 版）・plans/templates-out.notes.md
読み方: 計画と notes を通読し、根拠の行の一部を `git grep`・`sed` で確かめた（gates.json・bin/gl-capture.sh・bin/determinism.sh・templates/rpg-starter/Makefile・mk/game.mk・go/internal/scaffold・engine の test の templates/ 参照）。.flix の名前は引いていない（宣言の中身に触れる指摘が無いため。refactor 0 回・.flix への grep は「templates/ という文字列のパス」を探した 1 回だけ）。java・go・make・flix は流していない。

## 点数: 76 / 100

良い所: 門の役を 33 行に洗い、各行に根拠の行と移し先を付けている。「新しい的を足す → 同じ物を覆うと確かめる → 旧を外す」の順と、旧 6 本を段 6 まで消さない方針は正しい。前の計画のどこを上書きするかの表（§1）で、取り消した中間（bench へ移す）がはっきりしている。ノベルを「今はそろっていない」と言い切った点も良い。

足りない所: (1) game-starter を作り直す段 2 が、engine のテストと bench が今読んでいる game-starter の素材を壊す順になっている。(2)「移した後も同じことを確かめられるか」の証明が wasm の関数名の集合だけで、JVM 側と絵の覆いが測れていない。(3) 別リポで本当に組めるかの試しが段 6 の中に埋もれていて、engine から消す前の独立した確かめが無い。

## 必須の指摘

### 1. 段 2 で game-starter を作り直すと、engine のテストと bench が読む素材が消える（順の誤り）
- 根拠: `templates/game-starter/assets/Xolonium-Regular.ttf` を engine_tools/test の 17 ファイル（TestSoftRaster*・TestRenderPasses*・TestHeadlessRender* など）と render_gl/test が読む（`git grep` で 19 か所）。gates.json:103・106・107 で hd2d_town・scene3d・sprite_stress が `templates/game-starter/assets/` を reads に持つ。
- 計画は §2 行 14 で PixelMplus10 と KaiseiTokumin だけを ET へ写し、行 19 で rpg・retro3d の素材を BN へ写す。どちらも段 4。game-starter の素材は表に無く、作り直しは段 2。段 2 の終わりに engine_tools のテストと bench の check が赤になる。
- 直し: 段 2 の最初に「game-starter から外へ読まれているファイルの一覧」（engine の test・bench・gates.json の reads・Makefile）を作り、(a) 新しい骨組みにそのまま残すファイルとして決めるか、(b) 段 2 の前に ET・BN へ写す。行 14・19 に game-starter の行を足し、段 2 の「緑の門」に make test-engine_tools・render_gl・hd2d_town・scene3d・sprite_stress の check を入れる。

### 2.「同じことを確かめられる」の物差しが web の wasm だけで、JVM と絵の覆いが測れていない
- 根拠: §6 段 1 の前撮りは「wasm の engine の関数名の集合（retro3d・rpg 分）」と `usages --unused` と lint の当たりの数。段 6 の完了条件も「覆う範囲が前を含む」を wasm で見る。
- 旧 79 枚（hd2d 4・retro3d 16・rpg 16・tidepool 8 ほか）が守っていた engine の機能（例: hd2d の billboard の影の板・HD-2D の見た目、retro3d の PS1 風と霧、rpg の戦闘の UI とタイルマップ、tidepool の水と caustics の shader）が、新しい骨組みの 8〜12 枚と bench のどこへ移るかの表が無い。外すと engine の退行を拾う絵が消える機能がどれか分からない。
- `usages --unused` で新しく出た pub を「bench の場面かテストで使う」とあるが、件数も手間も数えていない（38 h の外）。
- 直し: 段 1 に「テンプレートごとに使っている engine の pub の一覧」（JVM 側。`bin/fge refactor usages` をテンプレートのフォルダで流す）と「機能 → 今の守り（どの絵・どの門）→ 移した後の守り」の表を足す。移し先の無い行は人に見せて「守りを捨てる」か「bench に場面を足す」を決める行を §7 に足す。`--unused` の新規分の手間を見積に入れる（件数が出るまで幅で）。

### 3. 別リポで組める確かめを、engine から消す前の独立した段にする（lib の作り方も書く）
- 根拠: §5.2 は「そのままで別の場所でも動く」とするが、engine の中のテンプレートの `lib/` は `bin/fpkg-store.sh link` が張る置き場への symlink（fpkg-store.sh:197）で、`lib/` は .gitignore。別リポでは `fge engines install <版>` に加え、`fge use-engine`（か engine-upgrade の写し）で lib をそろえる手順が要る。計画にこの手が無い。
- §5.4 の「engine の版は今の main の 1 つ前の release」と flix.toml の 0.127.0 の関係（今の最新の release か、layers 段 2 などの後で API が変わっていないか）も書かれていない。
- 段 6 が「別リポを作る」と「engine から git rm」を同じ段に入れている（12 h＋全量 2 h）。
- 直し: 段 6 を 6a（別リポを作り CI まで緑。engine は 1 行も変えない）と 6b（engine から外す）に割る。6a の前に 1 本（小さい hd2d か tidepool）で試し、手順（install → use-engine → check・test・render-all → reference 一致）を書き取ってから残りに広げる。flix.toml の版を「どの版に固定するか」を明記する。

### 4. engine の release が別リポのゲームを壊した時の決まりが無い
- 根拠: §5.6 は「門にしない・release の後に版を上げて CI を見る」、§8 は「緑である範囲だけ保つ」。赤だった時に誰がいつ直すか、直さない時は前の版に留めるのか、が無い。
- 直し: 「別リポは最後に緑だった engine の版に留まる。版を上げる PR が赤なら閉じて留まる。直すのは人が頼んだ時だけ」のような 1 行を決めとして §7 に足す（おすすめ付き）。README にも「どの engine の版で動くか」を書く。

### 5.「小さい」骨組みの線が無い（持たない物・行数の上限）
- 根拠: §3 の共通と 2D の欄に、title・DEBUG 起動・telemetry・webgpu-v1・keys.schema.json・walk.flow・tape.flow・web・lint/rules・reference 4〜6 枚・アドオンの受け口・窓の閉じるボタンの配線…と門の役が積み上がっている。2D の作り直しは 5 h、3D は 600 行・8 h とあるが、その数で収まる根拠が無い（3D は retro3d の 4,358 行の「半分以下」としか言っていない）。
- 直し: 2D・3D それぞれに「持つ物」「持たない物」（例: 戦闘・会話・セーブ・メニュー・複数の部屋・敵の AI・音楽の切り替えは持たない）を並べ、src の行数の上限（例: 2D 800 行・3D 900 行）を段 2・3 の完了条件にする。門の的にするために入れた物は「門のため」と印を付け、ゲームを作る人が消してよいかを書く。3D の見積は 8〜14 h の幅にする。

### 6. アドオンの受け口を段 2・3 で入れる理由と中身が 2D で合っていない
- 根拠: §3 共通で `src/Addon.flix`・`Addons.flix`・ctx を受ける 7 口（step・instances・draws・sky・light・environment・post）を最初から置くとする。7 口のうち sky・light・environment・instances は 3D の口（plugin-row-contract §1）。2D に置く口が定まっていない。仕組み本体は段 7 で、受け口だけ先に置くと段 7 の決め（row にするか get/set か）で作り直す。
- 直し: 受け口は段 7 へ寄せる（段 2・3 では置かない）か、2D の口の一覧を別に書く。どちらにするかを §7 の行にする。

### 7. 「アドオン」と「プラグイン」の言葉をそろえる
- 根拠: 人の決めは「engine はプラグインだけ」。novel-tape-plugins は Plugin。この計画は §3・段 7 で「アドオン（`addons/`・`bin/fge addon`）」、§4 で「プラグインの仕組み自体…はアドオン（段 7）と同じ土台」。同じ物に 2 つの名前が付いている（docs/engine-dev.md の「同じ物に別の名前を付けない」。Bevy は Plugin）。
- 直し: 1 つの語に決める行を §7 に足す（おすすめ: Plugin。人の言葉と Bevy に合う）。あわせて「engine はプラグインだけ」の置き場（engine リポの `addons/` か `plugins/` か、engine/ の外か）を書く。

### 8. ノベルを外す条件が、そのままでは確かめられない
- 根拠: §4 の外す条件 ①「9 群が全部そろう」は判定の手が無い。③ は e2e 8 本のうち true_ending・bookmark の 2 本だけ。② の「35 枚の画素差 0」は、2D 骨組み＋プラグインで描き方が変わると正しい変更でも落ちる。差が出た時の扱いが無い。
- 直し: README の 23 行それぞれに「確かめる物」（test の名前・flow の名前・場面の名前）を 1 つずつ割り当てた表にする（9 群に束ねず 23 行のまま）。③ は e2e の 8 本全部。② は「差 0 が原則。差が出たら場面ごとに前後を並べて人が通す」と書く。

### 9. ノベルのプラグイン化に要る engine 側の物を相談の行として出す
- 根拠: §4 の表は `exclusive`・`input`・`timeScale`・`save` の口・mixer の切り出し（engine_world/src/AudioMixer.flix 周り）を要る物に挙げる。これらは 2D 骨組みの中だけで済むのか、engine の pub が増えるのか書かれていない。§7 #10 は一般論だけ。
- 直し: §4 の各行に「骨組みの中で済む／engine の pub が要る見込み」の列を足し、engine 側の見込みの行は §7 に「engine 拡張の相談（次のノベル計画で根拠と代替案を出す）」として個別に出す。

### 10. go・bin の templates の決め打ちの洗い出しが途中
- 根拠: notes の「未確認: go 側の template 参照…の中の本当に直す所」。確かめた所でも表に無い物がある: go/internal/recordwrap/recordwrap.go:523・539（lint の誤りの文が「手本 engine の templates/tidepool-starter」を指す。外すと手本が消えた文が利用者に出る）・go/cmd_jvmprofile.go:19（使い方の例が hd2d-starter）・go/core_test.go:149（rpg-starter の reference のパス）・go/internal/scaffold/hooknote_test.go:35・testselect・dashboard・forbid・checkrefs の各 test。
- 直し: 段 1 の出力に「`git grep -n 'templates/<5 本の名前>'` の全件を行 # に割り当てた一覧」を足し、どの行にも割り当たらない件を 0 にしてから段 2 に入る。利用者に出る文（recordwrap の誤りの文など）は行 20 に入れる。

## 任意の指摘

1. 見積: 38 h の行の和に 0.3〜0.5 h の行が多い。型検査の赤・GUI の門（determinism・gl-capture・smoke-devtools）の撮り直しの回り直しを入れると 60 h は下限寄り。直近の実績（layers 段 2・区画 LOD 段 E の実時間）から幅を付けて 70〜90 h と書く方が人が段の区切りを決めやすい。
2. 行 8 の web の重い検査を bench/web3d_stress へ移すと、重い glb（retro3d の 28.8 MB の一部）を engine リポに写すことになる。テンプレートを外す得（リポが軽くなる）と食い合うので、写す MB を段 4 の前に測って書く。4 h も「preloadahead の画素一致・骨つき glb・decode budget」を全部通すには短く見える。
3. `fge new` の作り直し: 新しい game-starter が「埋める前の字」を持たない形になっても、全体の fge から古い版の engine（`--engine <古い版>`）で作る時は今の `ApplyTokens` が要る。scaffold の置換を消さず、両方の形を受けると書く。
4. 旧テンプレートが過去に別の名前だった場合、`git filter-repo --path` の 1 つでは改名の前の履歴が落ちる。`git log --follow --name-status` で旧名を洗い、`--path` に足す。
5. tag `templates/<名前>-last` は Makefile:842 の `git describe --match 'v[0-9]*'` に拾われないので安全。計画にこの確かめを 1 行書いておくと後の担当が迷わない。
6. 別リポの名前: Bevy・Godot は `examples`／`demo-projects`。`samples` でも通じるが、§7 #1 で候補を 2 つ並べると人が選びやすい。
7. 段 1 の「make verify の全量」は直近の release の門の記録（gates.json の time）で代えられるなら 2.5 h を削れる。代えられない理由があれば書く。
8. 段 5 で旧と新の基準を並べて両方緑にする期間は、release の門の時間が伸びる（render-all・gl-capture が倍）。その間は release を打たないのか、打つなら時間の見込みを書く。
9. §2 行 1 の `make test ALL=1` の時間の決め手（今は rpg 1m52）が変わる。gates.json の time の書き換えを行 28 に入れる。
10. add-template スキル（行 30）は名前ごと「骨組み 2 本の直し方」に替えるか、消して add-plugin へ寄せるかを決めると、スキルの一覧が短くなる。
