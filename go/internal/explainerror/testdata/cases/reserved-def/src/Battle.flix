mod Battle {
    pub def damage(atk: Int32, def: Int32): Int32 = atk - def
    pub def heal(hp: Int32): Int32 = hp + 1
}
