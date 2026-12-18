mod TestPluginActionInput {
    use Plugin.ActionInput

    @Test
    pub def expiry(): Unit \ Assert =
        let a=ActionInput.push(1,42,2,ActionInput.empty());
        let b=ActionInput.advance(a);
        Assert.assertEq(expected=(Some(42),None),(ActionInput.peek(1,b),ActionInput.peek(1,ActionInput.advance(b))))

    @Test
    pub def directionAtPress(): Unit \ Assert =
        let a=ActionInput.empty() |> ActionInput.push(1,-1,4) |> ActionInput.push(2,0,3) |> ActionInput.push(1,1,4);
        let b=ActionInput.consume(1,a);
        Assert.assertEq(expected=(Some(-1),Some(1),Some(0),None),
            (ActionInput.peek(1,a),ActionInput.peek(1,b),ActionInput.peek(2,b),ActionInput.peek(1,ActionInput.consume(1,b))))

    @Test
    pub def disabled(): Unit \ Assert =
        Assert.assertEq(expected=None,ActionInput.peek(1,ActionInput.push(1,42,0,ActionInput.empty())))
}
