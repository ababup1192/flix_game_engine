// 3 本の GPU バッファの転送計画。GPU や可変配列には触れない。
pub mod RenderPaint.Internal.WebGpuPaint.UploadPlan {
    // 単位はすべて byte。転送量は計画に含め、送信時に別の値を指定できないようにする。
    pub enum Capacity { case Capacity(Int32) }
    pub enum Offset { case Offset(Int32) }
    pub enum TransferSize { case TransferSize(Int32) }
    pub enum Alignment { case Alignment(Int32) }
    pub enum Demand { case Demand(Capacity, Offset, TransferSize) }
    pub enum Placement { case Placement(Capacity, Offset, TransferSize) }

    /// どれかが空きに入らなければ submit して 3 本とも頭から送る。
    /// 1 本だけ先に送ると、同じ encoder の書き込みを上書きする。
    pub def planUpload(instances: Demand, vertices: Demand, values: Demand): (Bool, Placement, Placement, Placement) =
        let submit = overflows(instances) or overflows(vertices) or overflows(values);
        (submit, placeIn(submit, instances), placeIn(submit, vertices), placeIn(submit, values))

    def overflows(demand: Demand): Bool =
        let Demand.Demand(Capacity.Capacity(capacity), Offset.Offset(used), TransferSize.TransferSize(need)) = demand;
        // align への切り上げで Int32 を超えた場合も先頭に戻す。
        used < 0 or need > capacity - used

    /// submit 後は先頭から送る。容量の倍が Int32 に収まらないときは必要量まで伸ばす。
    def placeIn(submit: Bool, demand: Demand): Placement =
        let Demand.Demand(cap, start, size) = demand;
        let Capacity.Capacity(capacity) = cap;
        let TransferSize.TransferSize(need) = size;
        let next = if (need <= capacity) cap
                   else if (capacity > Int32.maxValue() / 2) Capacity.Capacity(need)
                   else Capacity.Capacity(Int32.max(need, 2 * capacity));
        Placement.Placement(next, if (submit) Offset.Offset(0) else start, size)

    pub def aligned(cap: Capacity, used: Int32, alignment: Alignment, size: TransferSize): Demand =
        let Alignment.Alignment(align) = alignment;
        let start = (used + (align - 1)) / align * align;
        Demand.Demand(cap, Offset.Offset(start), size)
}
