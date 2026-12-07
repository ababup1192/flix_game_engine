# api Json の引き（notes）
- 原因: `api <語>` は節に当たらないと api-digest 全行を grep し、ファイル順の先頭 40 行を返す。名前の合う Mod（JsonCodec）に着かない。
- 直し: 節に当たらない英字 3 字以上の語は、名前に語を含む Mod（前方一致→途中一致・宣言の多い順・最大 5）を 1 行先頭に出す。語の特別扱いなし。
- 前: `api Json` 先頭 = フォント登録名の行 / 後: `[api] Mod 名に 'Json' を含む: JsonCodec・DocJson・ShaderJson（節ごと: bin/fge api JsonCodec）`
- TestRecall 2 本: 退行ではなく測りの古さ。guide が api を Mod ごと 1 行にまとめた（6d500c7ce）のに recall が件で上位 5 を数えていた＋tune272 の問いが 269→280 に増えた。数え方を groupAPI 単位に直し、floor.json を測り直した（dev 60.3/84.6・tune 46.4/65.7）。
