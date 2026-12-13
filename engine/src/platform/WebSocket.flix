// WebSocket — デスクトップ（LwjglNet）とブラウザ（WebNet）で共通に使えるバイナリ WebSocket クライアントの effect と型。
// ゲームは WebSocket.Client effect だけを呼び、実行環境ごとのハンドラ（LwjglNet.runWithIO / WebNet.runWithIO / WebSocket.runMock）で差し替える。
pub mod WebSocket {

    /// WebSocket 接続の状態。
    pub enum State with Eq, ToString {
        case Connecting
        case Open
        case Closed
    }

    /// 接続を識別する番号（connect が返す）。
    pub type alias SocketId = Int32

    /// 1 フレーム分の受信状態（純粋なゲーム更新へ渡す値）。
    pub type alias NetInput = {
        state = State,
        incoming = List[Vector[Int8]]
    }

    /// 純粋なゲーム更新からエンジン境界へ返す通信要求。
    pub enum NetCommand with Eq {
        case Connect(String)
        case Send(Vector[Int8])
        case Close
    }

    /// バイナリ WebSocket クライアント通信の effect。
    pub eff Client {
        /// 指定した ws:// または wss:// URL へ非同期に接続を開始し、接続 ID を返す。
        def connect(url: String): SocketId
        /// 接続の現在状態を返す。
        def state(id: SocketId): State
        /// バイナリメッセージを送信する（接続が開いていれば true）。
        def sendBytes(id: SocketId, data: Vector[Int8]): Bool
        /// 受信キューからバイナリメッセージを 1 件取り出す（無ければ None）。
        def pollBytes(id: SocketId): Option[Vector[Int8]]
        /// 接続を閉じる。
        def close(id: SocketId): Unit
    }

    /// テスト用モックの結果（送られた URL と送信バイナリ列の履歴）。
    pub type alias MockLog = {
        connectedUrls = List[String],
        sentMessages = List[(SocketId, Vector[Int8])],
        closedIds = List[SocketId]
    }

    /// WebSocket.Client をインメモリのモックで受ける（実ソケットを開かずに決定論テストを行う用）。
    /// incoming には pollBytes で順に返したいバイナリ列を渡す。
    pub def runMock(incoming: List[Vector[Int8]], f: Unit -> a \ ef): (a, MockLog) \ (ef - Client) = region rc {
        let nextId = Ref.fresh(rc, 1);
        let states = Ref.fresh(rc, Map.empty());
        let urls = Ref.fresh(rc, Nil);
        let sent = Ref.fresh(rc, Nil);
        let closed = Ref.fresh(rc, Nil);
        let inbox = Ref.fresh(rc, incoming);
        let result = run f() with handler Client {
            def connect(url, k) = {
                let id = Ref.get(nextId);
                Ref.put(id + 1, nextId);
                Ref.put(Map.insert(id, State.Open, Ref.get(states)), states);
                Ref.put(url :: Ref.get(urls), urls);
                k(id)
            }
            def state(id, k) = {
                let st = Map.getWithDefault(id, State.Closed, Ref.get(states));
                k(st)
            }
            def sendBytes(id, data, k) = {
                let isOpen = Map.getWithDefault(id, State.Closed, Ref.get(states)) == State.Open;
                if (isOpen) {
                    Ref.put((id, data) :: Ref.get(sent), sent);
                    k(true)
                } else {
                    k(false)
                }
            }
            def pollBytes(id, k) = {
                let isOpen = Map.getWithDefault(id, State.Closed, Ref.get(states)) == State.Open;
                if (not isOpen) k(None)
                else match Ref.get(inbox) {
                    case Nil => k(None)
                    case head :: rest =>
                        Ref.put(rest, inbox);
                        k(Some(head))
                }
            }
            def close(id, k) = {
                Ref.put(Map.insert(id, State.Closed, Ref.get(states)), states);
                Ref.put(id :: Ref.get(closed), closed);
                k(())
            }
        };
        let log: MockLog = {
            connectedUrls = List.reverse(Ref.get(urls)),
            sentMessages = List.reverse(Ref.get(sent)),
            closedIds = List.reverse(Ref.get(closed))
        };
        (result, log)
    }
}
