pub mod RouteLoad {
    use Plugin.{Population, Sweep}
    use fge::{Color, Mat4, Mesh3d, Mesh3dShapes, MultiMesh3d, Num, Scene3d, Vec3}

    pub def measure(): Unit \ IO = {
        let white = Color.rgb(1.0,1.0,1.0);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0,1.0,1.0),white));
        let knots = List.map(i -> {
            let x = Int32.toFloat64(i);
            (Vec3.v3(x,0.0,Num.sin(x*0.2)),0.1)
        },List.range(0,65));
        match Sweep.route(knots,4) {
            case None => println("no route")
            case Some(route) => List.forEach(n -> {
                let sample = Population.loopAlong({mesh=mesh, material=Scene3d.emissiveMaterial(white,1.0),
                    count=n, seconds=12.0, color=_ -> white, pose=u -> Mat4.translate(route#at(u)#position)});
                let reps = 1000000/n;
                List.forEach(b -> {
                    let total = List.foldLeft((sum,i) -> {
                        let mm = sample((Int32.toFloat64(i+b)+0.5)/60.0);
                        let blocks = MultiMesh3d.Backend.blocksOf(mm)#transforms;
                        sum+Vector.get(3,Vector.get(Vector.length(blocks)-1,blocks)#rows)
                    },0.0,List.range(0,reps));
                    println("batch ${n} 4 ${b} ${total}")
                },List.range(0,12))
            },250::10000::100000::Nil)
        }
    }
}
