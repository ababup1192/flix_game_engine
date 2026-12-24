# aim-pick

視線やカーソルの先にある 3D の物を 1 つ選びます。線が外れても、近い角度にあって、見えて、届く物なら拾います。小さい物や並んだ物を狙う時に使えます。

## 導入

ゲームのルートで `bin/fge plugin add aim-pick --example` を実行します。

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

- `AimPick.step(settings, dt, ray, blockers, targets, focus)` は 1 フレーム進め、新しい `focus` を返します。`focus#target` が今の対象です。始まりは `AimPick.noFocus()` です。
- `AimPick.pick(settings, ray, blockers, targets)` は直前の対象を考えずに 1 つ選びます。クリックした時だけ選ぶゲーム向けです。
- `AimPick.byRay` と `AimPick.byCone` は選び方の 2 段を別々に呼びます。間に別の判定（床へ置くなど）をはさむ時に使います。
- `AimPick.angleOf(maxDeg, ray, blockers, targets, target)` は、線から物までの角度です。長押しの間だけ広い角度で対象を保つ時に使います。

`ray` は `Camera3d.forwardRay(camera)`（画面の真ん中）か `Camera3d.screenPointToRay(camera, size, cursor)`（カーソル）です。

## 選ぶ順番

1. 線が当たる物のうち、いちばん手前。
2. 当たらなければ、`coneDeg` 以内で線にいちばん近い物。直前の対象は `stickyDeg` だけ近い物として比べ、`stickySeconds` かけて 0 に戻します。

どちらも、手前の箱に隠れた物と届かない物は選びません。`targets` の箱も、ほかの物を隠します。

## 注意点

- `coneDeg` を広げるほど拾いやすくなりますが、並んだ物では隣を選ぶことも増えます。0 にすると、ほぼ線だけになります。
- 既定値 5 度は、一人称の部屋で 2 m 以内の物を比べて選んだ値です。人が遊んで決めた値ではないので、ゲームごとに調整してください。
- 足元の物は、目からまっすぐ測ると遠くなります。一人称で歩くゲームは `{horizontal = 1.3, straight = 4.0}` のように、水平の距離で決めます。
- 選べない物の箱は `blockers` に渡します。選べる物の体を `blockers` にも入れると、自分の体で隠れます。
- 見えているかは、線にいちばん近い点と箱の真ん中の 2 点で調べます。両方が隠れて端だけ見えている物は、線を直接当てないと選ばれません。
- 触った時に起きる事、案内の表示、入力はゲーム側で決めます。
