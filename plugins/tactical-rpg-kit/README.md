# tactical-rpg-kit

手番ごとの攻撃と反撃を予測します。マップ、ユニットの型、乱数のシードはゲーム側で管理します。

## 導入

```sh
bin/fge plugin add tactical-rpg-kit --example
```

依存プラグインは [turn-gauge](../turn-gauge/) です。使用スコープは core です。

## API

- `damage(power, guard, minimum, maximum)` は攻撃力から防御力を引き、指定範囲に収めます。
- `counterDamage(hp, targetHp, distance, reach, compute, shield)` は反撃者と対象が生存し、射程内の場合に反撃量を返します。正の盾HPが残る場合、超過分は貫通しません。反撃倍率は引数のない関数 compute の中で適用します。射程外や戦闘不能の場合、この関数は実行されません。
- `forecast(hp, amount, rate, counter)` に防御側の残りHP、ダメージ、表示命中率（0〜100）、反撃量を渡します。致死攻撃なら命中時の反撃量 `onHit` は0です。必中なら回避時の `onMiss` も0です。
- `preview(rules, count, units, attack)` は手番順に攻撃予測を返します。各手番から後続のHP変化や死亡は推測しません。
- `connects(rate, sample)` には0〜9999の乱数を渡します。実行命中率は50%を超えると上方補正されます。表示80%なら `trueHit(80)` は8600です。乱数列を再現する場合は `randomStep` に1〜2147483646のシードを渡し、結果を次のシードに使います。

[サンプル](example.flix) · [テスト](test/)
