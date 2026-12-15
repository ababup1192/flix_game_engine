mod SiegeGrid {
    import java.lang.System
    import siege.GridSample

    def count(grid:SpatialGrid.SpatialGrid,x:Vector[Float64],z:Vector[Float64],i:Int32,total:Int32):Int32 =
        if(i>=Vector.length(x)) total else {
            let sum = SpatialGrid.foldNearIndex(grid,Vector.get(i,x),Vector.get(i,z),1.34,total,
                (acc,j,_,_) -> if(i>j) acc+1 else acc);
            count(grid,x,z,i+1,sum)
        }

    pub def measure(): Unit \ IO =
        let sim = new GridSample();
        List.forEach(frame -> {
            sim.advance(frame);
            let x = unsafe { Read[Global] } as IO { Array.toVector(sim.xs()) };
            let z = unsafe { Read[Global] } as IO { Array.toVector(sim.zs()) };
            List.forEach(i -> {
                let t = System.nanoTime();
                let expected = sim.javaCount();
                let a = System.nanoTime();
                let grid = SpatialGrid.build(2.0,x,z);
                let actual = count(grid,x,z,0,0);
                let c = sim.checkedTime(expected,actual);
                if(i<40) () else println("GRID ${frame} ${actual} ${a-t} ${c-a}")
            },List.range(0,140))
        },List#{120,960,2250})
}
