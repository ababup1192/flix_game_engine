// WhyNot: 葉の中の z を 0..31 の外にしない。層の中の前後は z でなく ZStack に積んだ順で決まる。
mod ZOrder {

    use fge::SortingLayer

    pub enum Layer with Eq, ToString {
        case Hud
        case Prompt
    }

    instance SortingLayer[Layer] {
        pub def zRange(layer: Layer): (Int32, Int32) =
            match layer {
                case Layer.Hud    => (0, 199)
                case Layer.Prompt => (300, 309)
            }
    }

    pub def layers(): List[Layer] = Layer.Hud :: Layer.Prompt :: Nil
}
