import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/alert_history_entry.dart';
import '../models/user_profile.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService._internal();
  DatabaseService._internal();

  static Database? _database;

  /// Bumped every time the alert history changes so the History tab can reload.
  final ValueNotifier<int> historyRevision = ValueNotifier<int>(0);

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<void> _createAlertHistoryTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS alert_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        timestamp INTEGER NOT NULL,
        disease TEXT NOT NULL,
        message TEXT NOT NULL,
        location TEXT NOT NULL,
        latitude REAL,
        longitude REAL,
        mapsUrl TEXT,
        emailSent INTEGER NOT NULL DEFAULT 0,
        emailStatus TEXT NOT NULL DEFAULT '',
        smsSent INTEGER NOT NULL DEFAULT 0,
        smsStatus TEXT NOT NULL DEFAULT ''
      )
    ''');
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'neuroguard.db');

    return await openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE profile (
            id INTEGER PRIMARY KEY,
            patientName TEXT NOT NULL,
            patientAge TEXT NOT NULL,
            patientLocation TEXT NOT NULL,
            patientGender TEXT NOT NULL,
            patientPhone TEXT NOT NULL,
            caretakerEmail TEXT NOT NULL,
            caretakerName TEXT NOT NULL,
            caretakerPhone TEXT NOT NULL,
            caretakerGender TEXT NOT NULL,
            latitude REAL,
            longitude REAL
          )
        ''');
        await _createAlertHistoryTable(db);

        // Insert initial default profile
        final defaultProfile = UserProfile.defaultProfile();
        await db.insert('profile', defaultProfile.toMap());
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE profile ADD COLUMN latitude REAL');
          await db.execute('ALTER TABLE profile ADD COLUMN longitude REAL');
          await _createAlertHistoryTable(db);
        }
      },
    );
  }

  Future<UserProfile> getProfile() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'profile',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );

    if (maps.isNotEmpty) {
      return UserProfile.fromMap(maps.first);
    } else {
      final defaultProfile = UserProfile.defaultProfile();
      await db.insert('profile', defaultProfile.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace);
      return defaultProfile;
    }
  }

  Future<void> saveProfile(UserProfile profile) async {
    final db = await database;
    await db.insert(
      'profile',
      profile.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---------------------------------------------------------------------------
  // Alert history
  // ---------------------------------------------------------------------------

  Future<int> insertAlertHistory(AlertHistoryEntry entry) async {
    final db = await database;
    final id = await db.insert('alert_history', entry.toMap());
    historyRevision.value++;
    return id;
  }

  /// Newest alerts first.
  Future<List<AlertHistoryEntry>> getAlertHistory() async {
    final db = await database;
    final rows = await db.query('alert_history', orderBy: 'timestamp DESC');
    return rows.map(AlertHistoryEntry.fromMap).toList();
  }

  Future<void> deleteAlertHistory(int id) async {
    final db = await database;
    await db.delete('alert_history', where: 'id = ?', whereArgs: [id]);
    historyRevision.value++;
  }

  Future<void> clearAlertHistory() async {
    final db = await database;
    await db.delete('alert_history');
    historyRevision.value++;
  }
}
