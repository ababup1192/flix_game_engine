mod RenderNullable {
    import java.util.Objects

    pub def optionalString(value: String): Option[String] =
        if (Objects.isNull(value)) None else Some(value)
}
