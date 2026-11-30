/// Platform-specific helpers chosen at compile time.
library;

export 'download_io.dart' if (dart.library.js_interop) 'download_web.dart';
export 'local_db_factory_io.dart' if (dart.library.js_interop) 'local_db_factory_web.dart';
