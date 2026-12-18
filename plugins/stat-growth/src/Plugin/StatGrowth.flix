pub mod Plugin.StatGrowth {
    pub def roll(rates: Vector[Int32], draw: Int32 -> Int32): List[Int32] =
        List.filter(i -> draw(i) < Vector.get(i, rates), List.range(0, Vector.length(rates)))

    def bit(i: Int32): Int32 = if (i <= 0) 1 else 2 * bit(i - 1)

    pub def mask(rates: Vector[Int32], draw: Int32 -> Int32): Int32 =
        List.foldLeft((bits, i) -> if (i < 31) bits + bit(i) else bits, 0, roll(rates, draw))

    pub def gain(bits: Int32, i: Int32): Int32 =
        if (i < 0 or i >= 31) 0 else {
            let shifted = bits / bit(i);
            shifted - 2 * (shifted / 2)
        }

    pub def count(bits: Int32, endIndex: Int32): Int32 =
        List.count(i -> gain(bits, i) == 1, List.range(0, Int32.max(0, Int32.min(31, endIndex))))
}
