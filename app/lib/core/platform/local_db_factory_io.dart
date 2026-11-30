import 'package:sembast/sembast_memory.dart';

/// Non-web builds (and tests) never use the browser edition's local store
/// for real; an in-memory database keeps them compiling and testable.
DatabaseFactory get localDatabaseFactory => databaseFactoryMemory;
