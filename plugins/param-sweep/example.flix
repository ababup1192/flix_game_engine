// bin/fge headless ParamSweepExample.report で 560 通りの条件を CSV に出力します。
mod ParamSweepExample {
    use Plugin.ParamSweep

    pub def report(): Unit \ IO =
        println(ParamSweep.csvRow(List#{"gear", "motor", "front", "rear"}));
        let result = ParamSweep.fold(560, List#{5, 7, 4, 4}, (), (_, row) -> {
            println(ParamSweep.csvRow(List.map(i -> "${i}", row)))
        });
        match result {
            case Ok(_) => ()
            case Err(e) => println("${e}")
        }
}
