import 'local_storage_web.dart'
    if (dart.library.io) 'local_storage_io.dart';
import 'storage_repository.dart';

/// 根据运行平台自动选择本地存储实现（桌面用真实 JSON 文件，网页用浏览器存储）。
ProjectStorageRepository createLocalStorageRepository() =>
    createPlatformStorageRepository();
