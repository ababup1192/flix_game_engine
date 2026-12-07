mod Task {
    pub def make(): { run = Int32, name = String } = { run = 1, name = "a" }
    pub def go(t: { run = Int32, name = String }): Int32 = t#run
}
