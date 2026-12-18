pub mod Plugin.RoguelikeKit {
    pub type alias Room = {
        shape = Int32, centerX = Int32, centerY = Int32,
        radiusX = Int32, radiusY = Int32, flipX = Bool, flipY = Bool
    }

    /// pick receives the draw index and exclusive upper bound. Stop after the requested draws.
    pub def draw(count: Int32, poolSize: Int32, pick: (Int32, Int32) -> Int32): Vector[Int32] =
        let size = if (poolSize < 0) 0 else poolSize;
        let draws = if (count < 0) 0 else if (count > size) size else count;
        let deck = List.foldLeft((cards, i) -> {
            let remaining = size - i;
            let n = pick(i, remaining);
            let offset = n - n / remaining * remaining;
            let j = i + (if (offset < 0) offset + remaining else offset);
            Vector.update(i, Vector.get(j, cards), Vector.update(j, Vector.get(i, cards), cards))
        }, Vector.range(0, size), List.range(0, draws));
        Vector.map(i -> Vector.get(i, deck), Vector.range(0, draws))

    /// outline takes the shape ID and signed offsets from the center.
    pub def contains(outline: (Int32, Int32, Int32) -> Bool, room: Room, x: Int32, y: Int32): Bool =
        let dx = x - room#centerX;
        let dy = y - room#centerY;
        Int32.abs(dx) <= room#radiusX and Int32.abs(dy) <= room#radiusY and
            outline(room#shape, if (room#flipX) -dx else dx, if (room#flipY) -dy else dy)
}
