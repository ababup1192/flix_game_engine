# 時刻だけで決まる動画と、手順の流し方

ゲームの動画には 2 つの道がある。

| 動画 | 何で決まるか | 撮り方 |
|---|---|---|
| flow の動画 | 入力の台本（`e2e/*.flow`）を流して World を進める | `bin/fge video <flow>`（[docs/flow.md](flow.md)） |
| 時刻の動画（PV・カットシーン・ループ動画） | 時刻から World を作る | `bin/fge video <名前>`（この文書） |

## 1. 書く物

入口（`<ゲーム>/src/dev/render/PvVideo.flix`。宣言は 1 行・引数なし・IO だけ。bin/headless-run がその形で拾う）:

```flix
mod PvVideo {
    use fge::{HeadlessLoad, Resources, TimelineVideo}

    pub def play(): Unit \ IO = TimelineVideo.main(load)

    def load(): TimelineVideo.Clip[Resources.With[Res.Res, World.World]] \ Fs.FileRead + IO =
        let res = HeadlessLoad.handle(Controls.loadDocs);
        { app = Game.app(res), seconds = Film.seconds(), isStill = _ -> false,
          worldAt = s -> Resources.of(res, World.at(s#time)) }
}
```

- `worldAt` は同じ時刻に同じ World を返す純粋な関数。動画は 6 秒ごとの区間に分けて並べて描くので、前のコマの結果を覚えて進める物は書けない。
  GPU で動く群れ（Simulation3d）は前の刻みから進むので、区間の境目で絵が飛ぶ。使う動画は flow で撮る。
- `isStill` が true の時刻は 1 枚だけ描いて使い回す（黒い画面・止め絵）。絵が動く時刻で true を返すと、動きのぼけが付かない。
- `s#offset` は 1 コマに何枚か重ねる時の、画素の中のずらし（画面の幅・高さを 1 とした値）。カメラに足すと縁がなめらかになる。使わなくてもよい。

`project.json`:

```json
"videos": {
  "pv": { "entry": "PvVideo.play", "about": "90 秒の PV", "fps": 24, "size": "1920x1080",
          "samples": 4, "quality": "high", "audio": "atelier/pv/pv.wav", "inputs": ["atelier/pv/*.json"] }
}
```

必須は `entry` だけ。長さは Flix の `seconds` が正で、ここには書かない。`inputs` は `assets/`・`textures`・`fonts` のほかに絵が読むファイル。

## 2. 撮る

```
bin/fge video                          # 使い方と動画の一覧
bin/fge video pv --quality draft       # 下書き（設計サイズ・重ねなし） → debug/video/pv-draft.mp4
bin/fge video pv                       # 宣言の画質 → debug/video/pv.mp4
bin/fge video pv --from 30 --to 48     # 区間だけ（音も同じ所から）
bin/fge render --at 31,34.5            # その時刻の絵を debug/at/ へ。並べた 1 枚は debug/sheet.png
```

- 画素は PNG を作らずに ffmpeg へ直に流す。区間ごとに最後の画質まで圧縮し、最後は圧縮し直さずにつなぐ。
- 途中で止めても、できた区間は `build/video/<名前>/` に残り、次はそこから続く。ソース・`assets/`・画質・大きさが変われば撮り直す。音だけの直しは最後のつなぎだけで済む。
  ゲームが読む独自の環境変数は見分けられないので、絵を変える物は `bin/fge video pv K=V` の形で渡す。`--fresh` で全部撮り直す。
- 描くのは WebGPU だけ。使えなければ CPU に替えずに止まる。
- 描く・GPU から受け取る・ffmpeg へ書く、は同時に進む（`FrameStream`）。どこで時間がかかったかは `build/video/<名前>/` の中の `worker-*.log` の `[timeline-time]` の行に出る。
- 同時に動く JVM は 3 本まで（`--jobs`）。

## 3. 外のツールを使う手順

Blender・Python・ffmpeg を順に呼ぶ作業は、シェルスクリプトでなく `project.json` の `tasks` に書く。シェルを通さないので、どの OS でも同じ書き方で動く。

```json
"tasks": {
  "bake": {
    "about": "部屋の光を書き出す", "env": { "SIZE": "4096" },
    "steps": [
      { "cmd": ["blender", "-b", "--factory-startup", "--python-exit-code", "1", "-P", "tools/bake.py", "--", "mesh", "${SIZE}"], "log": "debug/bake_mesh.log" },
      { "parallel": [
        { "cmd": ["blender", "-b", "-P", "tools/bake.py", "--", "day"], "log": "debug/bake_day.log" },
        { "steps": [ { "cmd": ["python3", "tools/moon.py"] }, { "task": "pack" } ] }
      ] }
    ]
  }
}
```

- `bin/fge task bake SIZE=2048` で流す。1 つの手順は `cmd`・`entry`（Flix の入口）・`task`（別の作業）・`steps`（順に）・`parallel`（同時に）のどれか 1 つ。
- `cmd` の先頭が `blender`・`ffmpeg`・`ffprobe`・`python3` なら、OS ごとの場所を探して置き換える。場所は `bin/fge tool` で見られ、環境変数 `FGE_BLENDER`・`FFMPEG`・`FGE_PYTHON` で替えられる。
- `${名前}` は `env` と `K=V` と環境変数の値になる。無い名前はエラー。`steps` の中だけで効く。
- 1 つ失敗するか Ctrl-C を受けると、同時に動いていた物も子のプロセスごと止め、`log` の末尾を見せる。
- `parallel` の数に上限は無い。JVM や Blender を何本も並べる時は、機械のメモリに合わせて書く。
