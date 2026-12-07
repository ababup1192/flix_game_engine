# templates-out 第 3.1 版のレビュー（2 回目・2026-12-06）

対象: plans/templates-out.md（第 3.1 版・202 行）・plans/templates-out.notes.md（末尾の節）
読み方: 全文を読み、review1 の必須 10 個の直しを 1 つずつ照らした。根拠は `ls`・`git grep`・`sed` と `bin/fge refactor search --cached`（1 回）・refactor の索引ファイル（build/refactor/spans-resolved.*.tsv）の中身で確かめた。.flix の宣言の本文には触れていない。.flix への grep は「`templates/` というパスの文字列」を探した 2 回だけ（宣言探しではない）。java・go・make・flix は流していない。

## 点数: 84 / 100（review1 は 76）

review1 の必須 10 個のうち 8 個は十分に直った。game-starter の素材を段 2-0 で先に写す順、段 6a・6b の分割、別リポを最後に緑だった版に留める決め、「小さい」の線（800・900 行と持たない物）、受け口を段 7 へ寄せる判断、ノベルの 22 行の照合表、go・bin の取りこぼしの行 35。どれも確かめられる形になった。
残る大きな穴は 2 つ。§2.5 の覆いの測り方（`--unused`）が、索引の範囲から見て成り立たない。§5.3 の lib のそろえ方の道具も違う。

### 担当の言う「e2e は 7 本」について
**7 本が正しい**。`templates/sound-novel-starter/e2e/` に .flow は 7 本（bookmark・kept_map・showcase・tape・tape_own_pace・tape_thanks・true_ending）と vocab.json がある。review1 の「8 本」は、計画の第 1 版 §4 の「e2e 8 本」をそのまま引いた誤り。同じく README の機能の表は **22 行**（第 1 版の「23 行」も誤り。README の 58 行目からの表は見出しと区切りを除いて 22 行）。第 3.1 版の数はどちらも合っている。§4 のテストの名前 20 個（TestTrace〜TestTapeCore）は test/ に全部ある。場面の名前（engawa・night・morning・lane・save・ask など）も reference/ にある。

### review1 の必須の照らし合わせ

| review1 | 状態 | 一言 |
|---|---|---|
| 1 game-starter の素材 | 直った | 行 34・段 2-0。小さい誤りは任意 1・2 |
| 2 覆いの物差し | **一部** | §2.5 の表は良い。`--unused` の測り方が成り立たない → 必須 1 |
| 3 別リポの試し・lib | **一部** | 6a・6b と 1 本の試しは良い。道具の選び方が違う → 必須 2 |
| 4 壊した時の決まり | 直った | §5 の 6・§7 #5 |
| 5 小さいの線 | 直った | 2D の 5 h は任意 4 |
| 6 受け口 | 直った | §3・§7 #13 |
| 7 用語 | **一部** | 決めは入ったが、文が壊れていて旧名も残る → 必須 4 |
| 8 ノベルの条件 | 直った | 22 行・7 本・差 0 の扱い |
| 9 engine 側の相談 | 直った | 「要」7 行を §7 #9 へ |
| 10 go・bin | 直った | 行 35・段 1 (c) |

## 必須の指摘

### 1. `refactor usages --unused` で「外した後に新しく出る pub」を数える方法は、索引の範囲から見て成り立たない
- 根拠: engine の根の refactor の索引（build/refactor/spans-resolved.decl.tsv・refs.tsv）に入っているのは engine・engine_world・engine_tools・render_gl とそのテストだけ。`templates/` も `bench/` も 0 件（tsv の中を数えた）。`search shots --cached` でも templates の宣言は出ない。
- このため、テンプレートからしか使われていない engine の pub は**今すでに `--unused` に出ている**。テンプレートを外しても新しく出る物は無い。逆に §2.5 の (a)「bench の場面で使う」で使い道を足しても、bench は索引の外なので `--unused` からは消えない。§2.5 の「6〜20 h」と段 6b の完了条件「覆う範囲が段 1 を含む」は、この物差しでは測れない。
- 直し: 物差しを「テンプレート 5 本が参照する engine の名前の集合」から「engine のテスト・bench・新しい骨組み 2 本が参照する集合」を引いた**差**にする。各フォルダで `bin/fge refactor index` を作り、refs の tsv から engine の名前空間への参照を拾う。この取り出し方（フォルダの索引に engine の名前がどう載るか）を段 1 の頭で 1 本試して書く。`--unused` の今の一覧は「元から誰も使っていない」物として別に扱う。6〜20 h は差の件数が出てから見積もり直す。

### 2. 別リポの lib をそろえる道具に `fge use-engine` を選ぶのは違う
- 根拠: go/internal/useengine/useengine.go:1-9・65・88。use-engine は「別の版へ**一時的に**そろえる」道具で、local.mk を書き、`~/.flix_ge_studio/engines/<版>` を見る。無ければ engine のタグを worktree に出して組む（heavy の鍵の内側）。`fge engines install` が入れる `$(FGE_HOME)/engines`（既定 `~/.flix_ge`）とは置き場が違う。CI で毎回組むのも重い。配った engine を使うゲームの普段の道は `make engine-upgrade [TO=<版>]`（mk/game.mk:168-170 → `bin/fge engine-upgrade`）。
- 直し: §5.3 の手順を「`fge engines install <版>` → `make engine-upgrade TO=<版>`（か `fge new` と同じ lib の写し）→ check・test・render-all → reference 一致」にする。use-engine は外す。6a の 1 本目の試しで「CI の新しい機械で lib が空の時に何が起きるか」（Flix が GitHub へ取りに行くのか、engine-upgrade が要るのか）を書き取る。

### 3. §2.5 で「足す」と決めた bench の場面の手間が、段と合計に入っていない
- 根拠: §2.5 は hd2d 1 h・retro3d 3 h・tidepool 2 h・rpg の 2D UI 4〜6 h（§7 #8 のおすすめ）で、計 10〜12 h。段 4 の 12 h は「行 8 の 8 h ＋ …」で、§2.5 の場面を含むのか読めない。§6 の合計にある「＋受け皿の追加」も数が無い。
- 直し: 段 4 を「web3d_stress 8 h ＋ ET の写し ＋ §2.5 の場面 10〜12 h」と分けて書き、合計の幅に足す（段 1〜6b はおよそ 80〜107 h）。§7 #8 の答えで 4〜6 h が出入りすると書く。

### 4. 用語をそろえる直しが文として壊れていて、旧名も残っている
- 根拠: 頭の「**用語**: 「Plugin」「部品」は使わず **Plugin** に統一する」は、置き換えの勢いで「アドオン」が消えた形で意味が通らない。§1 の表は今も「§4 Plugin（`addons/`・`bin/fge addon`）」と旧名のまま。
- 直し: 「アドオン・部品の語は使わず Plugin に統一」に直す。§1 の表の `addons/`・`bin/fge addon` は `plugins/`・`bin/fge plugin` にする（または「旧名」と注記する）。

### 5. determinism の的は e2e の flow ではなく、別の形の入力の台本
- 根拠: bin/determinism.sh:27-29 は `testdata/determinism/<名前>.flow` を読む。その頭（rpg-starter.flow:1-2）は「台本は実機のキー・マウスの代わり（FLIX_GE_INPUT_SCRIPT）。役の名前・start・until・expect は書けない」。e2e/*.flow とは書ける物が違う。計画の行 6 と §3 は「2D・3D の `e2e/walk.flow` が決定性の的」としている。
- §2.5 の rpg の行の「determinism（戦闘の乱数）」も違う。rpg の台本は題名 → 村を歩く → メニューを開いて閉じるで、戦闘に入らない。
- 直し: 行 6 の移し先を「`testdata/determinism/game-starter.flow`・`game-starter-3d.flow`（入力の台本の形）と determinism.sh の default_targets」にする。e2e/walk.flow とは別の物と書く。§2.5 の rpg の行から「戦闘の乱数」を外す。乱数を守りたいなら、2D 骨組みの台本に乱数を使う所（粒など）を通すかを決める。

## 任意の指摘

1. 行 34: engine/test/TestShaderExprRoundTrip.flix が読むのは `../templates/<path>` の tidepool の shader.json（行 12 と同じ物）で、game-starter の素材ではない。行 34 の列挙から外し、行 12 に寄せる。
2. 行 34 の段 2-0: bench/webgpu_v2/src/BakedCases.flix:96 が game-starter の Xolonium を読むのに、gates.json:114 の webgpu_v2 には reads が無い（今からある漏れ）。写すついでに reads を足す。写した Xolonium・PixelMplus10・KaiseiTokumin のライセンス表記（OFL・M+）を、写し先にファイルごと置くと書く。
3. 行 23 は段 6b だが、§3 の「その場で組める形・scaffold の差し替え 0.5 h」は段 2 にある。scaffold（go）の変更が段 2 と段 6b のどちらで入るかを 1 つにする。
4. 2D の見積 5 h は、1,211 → 800 行に減らす分と「門のため」の印付けを含めると短い。直近の作り直しの実績から幅（5〜8 h）にする。
5. §5.2 で `ENGINE_VERSION` ファイルと各 flix.toml の 2 か所に版を持つ。Makefile は flix.toml を読む（rpg Makefile:17）ので、食い違いを止める検査（CI の 1 行）を足すか、`ENGINE_VERSION` をやめて flix.toml だけにする。
6. 段 5「この間は release を打たない」は、人に任された「区切りのリリース」と重なる。段 5 の見込みの長さ（8 h）を書き、その間に区切りが来たら +15 分で打つ、を既定にする方が止まらない。
7. notes の「fpkg-store.sh:197 は第 1 版の引用のまま」は確かめた。197 行目は `templates/*/lib/...` の for で合っている。
