// 起動時に Plugin.Save.load の pending を World に保持し、チェックポイントで checkpoint を呼びます。
// 戻り値を World に戻し、App.addOutput に Plugin.Save.output を登録します。
pub mod SaveExample {
    pub def checkpoint(value: a, pending: Plugin.Save.Pending[a]): Result[String, Plugin.Save.Pending[a]] =
        if (Plugin.Save.isBlocked(pending)) Err("保存できません。セーブデータを確認してください。")
        else Ok(Plugin.Save.request(value, pending))
}
