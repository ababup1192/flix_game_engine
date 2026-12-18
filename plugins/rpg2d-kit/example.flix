// Rpg2dKitExample.enterShop() のように移動後の視界を渡し、敵の表示には visible、地形には seen を使います。
mod Rpg2dKitExample {
    pub def enterShop(): Plugin.Rpg2dKit.Memory =
        let street = Plugin.Rpg2dKit.observe(Set#{(0, 0), (1, 0)}, Plugin.Rpg2dKit.empty());
        Plugin.Rpg2dKit.observe(Set#{(1, 0), (1, 1)}, street)
}
