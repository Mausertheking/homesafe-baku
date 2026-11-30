import 'package:sembast_web/sembast_web.dart';

/// Browser edition: IndexedDB (survives reloads, holds photos comfortably).
DatabaseFactory get localDatabaseFactory => databaseFactoryWeb;
