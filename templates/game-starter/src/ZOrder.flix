// WhyNot: 葉の中の z を 0..31 の外にしない。層の中の前後は z でなく ZStack に積んだ順で決まる。
mod ZOrder {

    use fge::SortingLayer

    pub enum Layer with Eq, ToString {
        case Scene
        // WhyNot: Frame の z を compose に任せない。App.withStaticLayer で 1 度だけ作る静的な絵で compose を通らないので、zRange の bottom で引く。
        case Frame
        case Prompt
    }

    instance SortingLayer[Layer] {
        pub def zRange(layer: Layer): (Int32, Int32) =
            match layer {
                case Layer.Scene  => (0, 199)
                case Layer.Frame  => (200, 209)
                case Layer.Prompt => (300, 309)
            }
    }

    pub def layers(): List[Layer] = Layer.Scene :: Layer.Frame :: Layer.Prompt :: Nil
}
