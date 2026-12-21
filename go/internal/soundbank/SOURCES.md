# Sound Studio 素材の出典

[samples.csv](samples.csv) の各行に素材 ID、分類、長さ、原題、作者、原典、個別ライセンス、切り出し開始秒、変換前と変換後の SHA-256 を記録した。
個別の音源は [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)。録音、フォーリー、加工済みのゲーム効果音を含む。
ファイル単位の条件とデータセットの編集物に対する条件は別々に確認する。

## Kenney

[Impact Sounds 1.0](https://kenney.nl/assets/impact-sounds) by Kenney, 2019-12-19.
[取得したアーカイブ](https://github.com/mge372585-png/kenney-audio-packs/blob/72299517d40a4b0f04e2bb9cfc425ad4f9203813/kenney_impact-sounds.zip) の License.txt で CC0 を確認。SHA-256 は
`029d734af1582474edf3a694d1b0cebc97c1c152f2f39fa34d4c2bafc5de77f8`。
同じ波形のカーペットの足音 2 個を除いた 128 個。

## Freesound / FSD50K

Eduardo Fonseca, Xavier Favory, Jordi Pons, Frederic Font, Xavier Serra.
[FSD50K: an Open Dataset of Human-Labeled Sound Events](https://doi.org/10.5281/zenodo.4060432).
データセットの編集物は [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。
[音声の取得元](https://huggingface.co/datasets/Fhrozen/FSD50k/tree/ccf1acaff12f3f4a4c10052dddafbb6d22152c9b/clips/dev)。
原典の FSD50K.metadata.zip（SHA-256 `9a738e032546f9a2c6e3d04566928d04a65fb79b422cc9d78bb781723537bd19`）の
dev_clips_info_FSD50K.json で license が CC0 1.0 のものを 208 個抽出。
さらに [eval の音声](https://huggingface.co/datasets/Fhrozen/FSD50k/tree/ccf1acaff12f3f4a4c10052dddafbb6d22152c9b/clips/eval) から eval_clips_info_FSD50K.json で個別に CC0 1.0 と確認した 33 個を抜粋。4 案の比較用に対象の音が鳴る区間を選んだ。
各 fs 番号は Freesound の ID。各作者とリンクは samples.csv にある。セットを再配布するときはこの出典と加工の記載を添える。

## 加工

各ファイルをモノラルにミックスし、36 Hz のハイパス、32 kHz へのポリフェーズリサンプリング、抜粋、両端のフェード、ピーク 0.85 へのゲイン調整を施し、16 bit PCM WAV として保存した。
試聴時はここから 48 kHz ステレオに変換し、合成音とミックスする。素材ファイル合計は約 14.9 MiB。Go バイナリに同梱するので、生成時のダウンロードは不要。
