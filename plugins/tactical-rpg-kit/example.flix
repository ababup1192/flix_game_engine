// 戦闘予測の表示時に TacticalRpgKitExample.duel() を呼ぶ。攻撃力、防御力、命中率を自分のゲームの値に置き換える。
mod TacticalRpgKitExample {
    use Plugin.TacticalRpgKit

    pub def duel():TacticalRpgKit.Forecast =
        let hit=TacticalRpgKit.damage(8,3,1,40);
        let reply=TacticalRpgKit.counterDamage(5,10,1,1,() -> 3,0);
        TacticalRpgKit.forecast(5,hit,80,reply)
}
