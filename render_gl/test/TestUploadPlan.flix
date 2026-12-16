// WebGPU の 3 本の Stream（instance・頂点・values）を 1 つの pass ぶん送る時に、submit するか・送る位置・buffer を伸ばす大きさを決める所（planUpload）を固定する。
mod RenderPaint.Internal.WebGpuPaint.TestUploadPlan {
    use RenderPaint.Internal.WebGpuPaint.UploadPlan.{Alignment, aligned, Capacity, Demand, Offset, Placement, TransferSize, planUpload}

    def demand(cap: Int32, start: Int32, size: Int32): Demand =
        Demand.Demand(Capacity.Capacity(cap), Offset.Offset(start), TransferSize.TransferSize(size))

    def result(plan: Placement): (Int32, Int32, Int32) =
        let Placement.Placement(Capacity.Capacity(cap), Offset.Offset(start), TransferSize.TransferSize(size)) = plan;
        (cap, start, size)

    def inspect(plan: (Bool, Placement, Placement, Placement)): (Bool, (Int32, Int32, Int32), (Int32, Int32, Int32), (Int32, Int32, Int32)) =
        let (submit, i, v, u) = plan;
        (submit, result(i), result(v), result(u))

    /// 3 本とも空きに入れば submit せず、使った所の後ろへ送る（大きさはそのまま）。
    @Test
    def testAllFitSendAfterUsed(): Unit \ Assert =
        Assert.assertEq(expected = (false, (1000, 100, 200), (2000, 300, 500), (400, 40, 24)),
                        inspect(planUpload(demand(1000, 100, 200), demand(2000, 300, 500), demand(400, 40, 24))))

    /// 1 本（頂点）だけが空きに入らなくても submit し、3 本とも頭から送る。
    @Test
    def testOneOverflowSendsAllFromHead(): Unit \ Assert =
        Assert.assertEq(expected = (true, (1000, 0, 200), (2000, 0, 500), (400, 0, 24)),
                        inspect(planUpload(demand(1000, 100, 200), demand(2000, 1900, 500), demand(400, 40, 24))))

    /// 頭からでも入らない本は、要る大きさと倍の大きい方へ伸ばす（2000 → 4000・400 → 1000）。
    @Test
    def testTooLargeGrowsToNeedOrDouble(): Unit \ Assert =
        Assert.assertEq(expected = (true, (1000, 0, 200), (4000, 0, 2500), (1000, 0, 1000)),
                        inspect(planUpload(demand(1000, 0, 200), demand(2000, 0, 2500), demand(400, 0, 1000))))

    /// ちょうど入る（800 + 200 = 1000）時は submit しない。
    @Test
    def testExactFitDoesNotSubmit(): Unit \ Assert =
        let (submit, _, _, _) = planUpload(demand(1000, 800, 200), demand(2000, 0, 0), demand(400, 0, 0));
        Assert.assertFalse(submit)

    /// ちょうど入る時は、使った所の後ろ（800）へ送り、大きさは 1000 のまま。
    @Test
    def testExactFitSendsAfterUsedWithSameSize(): Unit \ Assert =
        let (_, instances, _, _) = planUpload(demand(1000, 800, 200), demand(2000, 0, 0), demand(400, 0, 0));
        Assert.assertEq(expected = (1000, 800, 200), result(instances))

    /// 1 バイト溢れる（801 + 200 = 1001）時は submit する。
    @Test
    def testOneByteOverSubmits(): Unit \ Assert =
        let (submit, _, _, _) = planUpload(demand(1000, 801, 200), demand(2000, 0, 0), demand(400, 0, 0));
        Assert.assertTrue(submit)

    @Test
    def testLargeOffsetDoesNotWrap(): Unit \ Assert =
        let (submit, first, _, _) = planUpload(demand(2000000000, 1900000000, 400000000), demand(0, 0, 0), demand(0, 0, 0));
        Assert.assertTrue(submit);
        Assert.assertEq(expected = (2000000000, 0, 400000000), result(first))

    @Test
    def testLargeCapacityGrowsWithoutWrapping(): Unit \ Assert =
        let (submit, _, _, last) = planUpload(demand(0, 0, 0), demand(0, 0, 0), demand(1200000000, 0, 1300000000));
        Assert.assertTrue(submit);
        Assert.assertEq(expected = (1300000000, 0, 1300000000), result(last))

    @Test
    def testAlignmentUsesRemainingSpace(): Unit \ Assert =
        let alignedDemand = n -> aligned(Capacity.Capacity(512), n, Alignment.Alignment(256), TransferSize.TransferSize(256));
        let (exact, first, _, _) = planUpload(alignedDemand(255), demand(0, 0, 0), demand(0, 0, 0));
        Assert.assertFalse(exact);
        Assert.assertEq(expected = (512, 256, 256), result(first));
        let (overflow, _, _, _) = planUpload(alignedDemand(257), demand(0, 0, 0), demand(0, 0, 0));
        Assert.assertTrue(overflow)

    @Test
    def testAlignedOffsetOverflowRestarts(): Unit \ Assert =
        let request = aligned(Capacity.Capacity(Int32.maxValue()), Int32.maxValue(), Alignment.Alignment(256), TransferSize.TransferSize(4));
        let (submit, first, _, _) = planUpload(request, demand(0, 0, 0), demand(0, 0, 0));
        Assert.assertTrue(submit);
        Assert.assertEq(expected = (Int32.maxValue(), 0, 4), result(first))
}
