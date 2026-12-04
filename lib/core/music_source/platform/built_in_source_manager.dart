import 'platform_manager.dart';

/// 兼容层。
///
/// 平台管理器曾叫 `BuiltInSourceManager`，但应用已不内置任何平台：平台集合
/// 完全来自用户导入的配置。实现搬到了 [PlatformManager]，这里只保留旧名别名，
/// 让还没迁移的调用点继续编译。新代码请直接用 `platform_manager.dart`。
@Deprecated('Use PlatformManager from platform_manager.dart instead')
typedef BuiltInSourceManager = PlatformManager;
