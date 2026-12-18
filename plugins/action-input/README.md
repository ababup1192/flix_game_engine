# action-input

先行入力。押した瞬間の方向などを保持し、成立した操作だけ消費。

## 導入

`bin/fge plugin add action-input --example`

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

押した瞬間に Plugin.ActionInput.push(action, payload, ticks, buffer) を呼ぶ。peek で最古の候補を読み、成立時だけ consume し、シミュレーションの各 tick の末尾で advance する。

## 注意点

push の期限には最初の tick を含みます。描画フレームではなく固定更新の最後に advance を呼びます。
