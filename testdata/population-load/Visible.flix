pub mod Visible {
    pub def measure(): Unit \ IO = {
        let white = Color.rgb(1.0,1.0,1.0);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0,1.0,1.0), white));
        List.forEach(n -> {
            let base = MultiMesh3d.build(mesh,n,i -> Mat4.translate(Vec3.v3(Int32.toFloat64(i),0.0,0.0)));
            let colored = MultiMesh3d.withColors(i -> Color.rgb(Int32.toFloat64(i)/Int32.toFloat64(n),0.5,1.0),base);
            List.forEach(mode -> {
                let mm = if (mode == 3) base else colored;
                let reps = 1000000/n;
                List.forEach(b -> {
                    let total = List.foldLeft((sum,i) -> {
                        let edge = Int32.toFloat64(n)/2.0 + Int32.toFloat64(Int32.modulo(i+b,8));
                        let visible = MultiMesh3d.Backend.visibleBlocks(box ->
                            if (mode == 0) box#min#x < edge*3.0
                            else if (mode == 2) Int32.modulo(Num.floorInt(box#max#x-2.0)/256,2) == Int32.modulo(i,2)
                            else box#min#x < edge,mm);
                        match visible {
                            case None => sum
                            case Some(v) =>
                                let count = MultiMesh3d.countOf(v);
                                let color = MultiMesh3d.colorAt(MultiMesh3d.Backend.blocksOf(v)#colors,count-1);
                                sum+color#r+Int32.toFloat64(count)
                        }
                    },0.0,List.range(0,reps));
                    println("batch ${n} ${mode} ${b} ${total}")
                },List.range(0,12))
            },List.range(0,4))
        },250::10000::100000::Nil)
    }
}
