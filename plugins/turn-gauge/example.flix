// 行動確定時に previewIds を呼び、返った ID 順にカードを並べる。id は一意、speed と cost は正の値。
mod TurnGaugeExample {
    use Plugin.TurnGauge

    pub type alias Actor = { id = Int32, speed = Int32, gauge = Int32 }

    pub def previewIds(cost: Int32, count: Int32, actors: List[Actor]): List[Int32] =
        let rules: TurnGauge.Rules[Actor] = {
            cost = cost, id = a -> a#id, rate = a -> a#speed,
            charge = a -> a#gauge, update = (a, n) -> { gauge = n | a }
        };
        List.map(a -> a#id, TurnGauge.preview(rules, count, actors))
}
