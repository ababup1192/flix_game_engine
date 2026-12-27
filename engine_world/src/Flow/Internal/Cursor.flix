// Flow.Internal.Cursor — 流している途中の位置（World・流したフレーム・履歴）。ゲームからは使わない。
pub mod Flow.Internal.Cursor {
    use Flow.Played
    use Flow.Internal.Rest.{RestOf, jumped, restFrom}

    /// 流している途中の物。frames と history は新しい順。World に依らない物は rest。
    // WhyNot: 持ち越し・手・フレーム数・印・返事待ちを PlayState に平らに並べない — w に多相な runLine・press などの Monomorph が
    //   `{ x = .. | c }` と欄を読む式ごとに Hand と Awaiting まで展開した型の木を作り直して重い。触るのは多相でない def だけにする。
    // WhyNot: 4 欄の record のまま runLine・press などに渡さない — `{ x = .. | c }` と欄を読む式ごとに record の型の木が w ごとの
    //   Monomorph に載る。読み書きは下の小さな def に閉じる。
    pub type alias PlayRec[w] = { world = w, frames = List[PlayedOf[w]], history = List[w], rest = RestOf }

    pub enum PlayState[w](PlayRec[w])

    pub def playRec(c: PlayState[w]): PlayRec[w] = match c { case PlayState.PlayState(r) => r }

    pub def beginAt(start: { world = w, state = App.StepState }): PlayState[w] =
        PlayState.PlayState({ world = start#world, frames = Nil, history = start#world :: Nil, rest = restFrom(start#state) })

    pub def worldIn(c: PlayState[w]): w = playRec(c)#world

    pub def restIn(c: PlayState[w]): RestOf = playRec(c)#rest

    /// 流したフレーム（先頭から）。
    pub def playedIn(c: PlayState[w]): List[Played[w]] = List.reverse(List.map(playedRec, playRec(c)#frames))

    pub def withWorld(c: PlayState[w], world: w): PlayState[w] = PlayState.PlayState({ world = world | playRec(c) })

    pub def withRest(c: PlayState[w], rest: RestOf): PlayState[w] = PlayState.PlayState({ rest = rest | playRec(c) })

    /// World を差し替え、履歴をその World 1 つから始め直す（start・saveload）。
    pub def restartedWith(c: PlayState[w], world: w, rest: RestOf): PlayState[w] =
        PlayState.PlayState({ world = world, history = world :: Nil, rest = rest | playRec(c) })

    /// back フレーム前の World へ戻す（その先の履歴は捨てる）。無ければ None。
    pub def rewoundBy(c: PlayState[w], back: Int32): Option[PlayState[w]] =
        let rec = playRec(c);
        List.nth(back, rec#history) |> Option.map(world ->
            PlayState.PlayState({ world = world, history = List.drop(back, rec#history), rest = jumped(rec#rest) | rec }))

    /// 1 フレーム進めた後: 後の World・そのフレームの記録・履歴（上限まで）・rest を差し替える。
    pub def steppedTo(c: PlayState[w], played: PlayedOf[w], after: w, rest: RestOf): PlayState[w] =
        let rec = playRec(c);
        PlayState.PlayState({ world = after, frames = played :: rec#frames,
                              history = List.take(App.historyLimit(), after :: rec#history), rest = rest })

    pub enum PlayedOf[w](Played[w])

    pub def playedRec(p: PlayedOf[w]): Played[w] = match p { case PlayedOf.PlayedOf(r) => r }
}
