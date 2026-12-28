# 旧版 IPA 迁移与回退方案

> 当前阶段（P0）：仅冻结契约与合成旧版快照 fixture（`ios-native/Tests/Fixtures/migration/legacy_snapshot.json`）。真实覆盖升级与重签演练将在 P7 完成。

- **旧版只读键**：`subs_server_profiles_v1`、`subs_active_server_id_v1`、`subs_biometric_lock_enabled`、`subs_local_notifications_enabled`、`subs_theme_preset`、`subs_theme_mode`、`subs_theme_glass`、`subs_navigation_v1`、`subs_navigation_saved_preset_v1`；Keychain 前缀 `token_`、`expires_`。
- **预览隔离**：`Preview` 配置使用独立 Bundle ID 与 App Group，不会读取或污染正式安装数据。
- **回退原则**：不删旧工程、不移动已有发布标签；正式切换须另行 PR 评审。
