import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/services/app_update_service.dart';
import 'package:hakimi_vocab/services/user_data_backup.dart';

void main() {
  group('AppUpdateService.isNewerVersion', () {
    test('detects strictly newer major/minor/patch versions and strips v prefix', () {
      expect(AppUpdateService.isNewerVersion('v0.4.3', '0.4.2'), isTrue);
      expect(AppUpdateService.isNewerVersion('v0.10.0', '0.4.9'), isTrue);
      expect(AppUpdateService.isNewerVersion('V1.0.0', 'v0.9.9'), isTrue);
      expect(AppUpdateService.isNewerVersion('0.5.0', '0.4.99+12'), isTrue);
      expect(AppUpdateService.isNewerVersion('v0.4.3', '0.4.3-beta.1'), isTrue);
      expect(AppUpdateService.isNewerVersion('v2.1', '2.0.9'), isTrue);
    });

    test('returns false for equal, older, or invalid versions', () {
      expect(AppUpdateService.isNewerVersion('v0.4.3', '0.4.3'), isFalse);
      expect(AppUpdateService.isNewerVersion('0.4.3', 'v0.4.3+101'), isFalse);
      expect(AppUpdateService.isNewerVersion('v0.4.2', '0.4.3'), isFalse);
      expect(AppUpdateService.isNewerVersion('v0.4.9', '0.10.0'), isFalse);
      expect(AppUpdateService.isNewerVersion('v0.4.3-beta.1', '0.4.3'), isFalse);
      expect(AppUpdateService.isNewerVersion('', '0.4.3'), isFalse);
      expect(AppUpdateService.isNewerVersion('v0.4.3', ''), isFalse);
      expect(AppUpdateService.isNewerVersion('release-abc', '0.4.3'), isFalse);
      expect(AppUpdateService.isNewerVersion('v0.4.3.1', '0.4.3'), isFalse);
    });
  });

  group('AppUpdateService release parsing & mirror URL building', () {
    test('extracts primary APK asset, size, and changelog from GitHub release JSON', () {
      final release = AppUpdateService.parseLatestReleaseJson({
        'tag_name': 'v0.4.4',
        'name': 'HakimiVocab v0.4.4',
        'body': '- 新增应用内自动更新\n- 新增学习数据 JSON 备份与恢复',
        'html_url':
            'https://github.com/akaloikyr-maker/hakimi_vocab/releases/tag/v0.4.4',
        'published_at': '2026-12-18T02:00:00Z',
        'assets': [
          {
            'name': 'checksums.txt',
            'size': 256,
            'browser_download_url':
                'https://github.com/akaloikyr-maker/hakimi_vocab/releases/download/v0.4.4/checksums.txt',
          },
          {
            'name': 'HakimiVocab-v0.4.4-arm64-v8a-release.apk',
            'size': 26214400,
            'browser_download_url':
                'https://github.com/akaloikyr-maker/hakimi_vocab/releases/download/v0.4.4/HakimiVocab-v0.4.4-arm64-v8a-release.apk',
          },
        ],
      });

      expect(release, isNotNull);
      expect(release!.tagName, 'v0.4.4');
      expect(release.versionLabel, 'v0.4.4');
      expect(release.apkName, 'HakimiVocab-v0.4.4-arm64-v8a-release.apk');
      expect(release.apkSizeBytes, 26214400);
      expect(release.formattedSize, '25.0 MB');
      expect(release.changelog, contains('学习数据 JSON 备份与恢复'));
      expect(
        release.apkDownloadUrl,
        'https://github.com/akaloikyr-maker/hakimi_vocab/releases/download/v0.4.4/HakimiVocab-v0.4.4-arm64-v8a-release.apk',
      );
    });

    test('returns null when release JSON has no APK asset or missing tag', () {
      expect(
        AppUpdateService.parseLatestReleaseJson({
          'tag_name': 'v0.4.4',
          'assets': [
            {
              'name': 'source.zip',
              'size': 1024,
              'browser_download_url': 'https://github.com/a/b/source.zip',
            },
          ],
        }),
        isNull,
      );

      expect(
        AppUpdateService.parseLatestReleaseJson({
          'tag_name': '',
          'assets': [
            {
              'name': 'app.apk',
              'size': 1024,
              'browser_download_url': 'https://github.com/a/b/app.apk',
            },
          ],
        }),
        isNull,
      );
    });

    test('builds accelerated mirror URLs cleanly and preserves direct fallback', () {
      const direct =
          'https://github.com/akaloikyr-maker/hakimi_vocab/releases/download/v0.4.4/app.apk';

      expect(
        AppUpdateService.buildAcceleratedUrl(direct),
        'https://ghfast.top/$direct',
      );
      expect(
        AppUpdateService.buildAcceleratedUrl(
          direct,
          proxyPrefix: 'https://gh-proxy.com',
        ),
        'https://gh-proxy.com/$direct',
      );
      expect(
        AppUpdateService.buildAcceleratedUrl(
          'https://ghfast.top/$direct',
          proxyPrefix: 'https://ghfast.top/',
        ),
        'https://ghfast.top/$direct',
      );
      expect(
        AppUpdateService.buildAcceleratedUrl(direct, proxyPrefix: ''),
        direct,
      );

      final acceleratedCandidates = AppUpdateService.buildCandidateDownloadUrls(
        directUrl: direct,
        route: UpdateDownloadRoute.accelerated,
      );
      expect(acceleratedCandidates, ['https://ghfast.top/$direct', direct]);

      final directCandidates = AppUpdateService.buildCandidateDownloadUrls(
        directUrl: direct,
        route: UpdateDownloadRoute.direct,
      );
      expect(directCandidates, [direct]);
    });
  });

  group('UserDataBackup export, validation, and corruption interception', () {
    test('round-trips dynamic user tables and preferences without static vocab tables', () {
      final exportedAt = DateTime.utc(2026, 12, 18, 1, 53);
      final backup = UserDataBackup(
        schemaVersion: UserDataBackup.currentSchemaVersion,
        exportedAt: exportedAt,
        preferences: const UserDataBackupPreferences(
          nickname: '星穹背词官',
          pronunciationAccent: PronunciationAccent.uk,
          hapticEnabled: true,
          selectedBookId: 'ielts',
          dailyNewGoal: 45,
          dailyReviewCap: 180,
          bookSortMode: BookSortMode.progressDesc,
          themePackId: 'obsidian_amber',
        ),
        wordProgressRows: [
          WordProgress(
            wordId: 101,
            stage: 2,
            status: WordLearningStatus.learning,
            isStarred: true,
            learnedDate: '2026-12-17',
            nextReviewAt: DateTime.utc(2026, 12, 19),
            reps: 2,
            lapseCount: 1,
            updatedAt: DateTime.utc(2026, 12, 18),
          ).toMap(),
          WordProgress(
            wordId: 102,
            stage: 6,
            status: WordLearningStatus.mastered,
            isStarred: false,
            learnedDate: '2026-12-10',
            nextReviewAt: DateTime.utc(2027, 1, 10),
            reps: 6,
            updatedAt: DateTime.utc(2026, 12, 18),
          ).toMap(),
        ],
        dailyLogRows: [
          const DailyLog(
            dateStr: '2026-12-17',
            checkedIn: true,
            goalReached: true,
            newCount: 30,
            reviewCount: 42,
          ).toMap(),
          const DailyLog(
            dateStr: '2026-12-18',
            checkedIn: true,
            goalReached: false,
            newCount: 15,
            reviewCount: 20,
          ).toMap(),
        ],
        customWordRows: [
          CustomWord(
            id: 1,
            word: 'serendipity',
            wordLower: 'serendipity',
            phonetic: 'ˌserənˈdɪpəti',
            translation: 'n. 机缘巧合',
            sourceWordId: 101,
            createdAt: DateTime.utc(2026, 12, 17),
            updatedAt: DateTime.utc(2026, 12, 17),
          ).toMap(),
          CustomWord(
            id: 2,
            word: 'ephemeral',
            wordLower: 'ephemeral',
            translation: 'adj. 短暂的',
            sourceWordId: null,
            createdAt: DateTime.utc(2026, 12, 18),
            updatedAt: DateTime.utc(2026, 12, 18),
          ).toMap(),
        ],
        userPlanRows: [
          UserPlan(
            id: 1,
            content: '月底前背完雅思核心 500 词',
            isCompleted: false,
            createdAt: DateTime.utc(2026, 12, 15),
          ).toMap(),
        ],
      );

      final jsonString = backup.toJsonString();
      final decodedMap = jsonDecode(jsonString) as Map<String, dynamic>;
      final tablesMap = decodedMap['tables'] as Map<String, dynamic>;

      // Must strictly exclude static vocab.db tables.
      expect(tablesMap.containsKey('words'), isFalse);
      expect(tablesMap.containsKey('books'), isFalse);
      expect(tablesMap.containsKey('book_words'), isFalse);
      expect(tablesMap.containsKey('metadata'), isFalse);

      final parsed = UserDataBackup.parseAndValidate(jsonString);
      expect(parsed.schemaVersion, UserDataBackup.currentSchemaVersion);
      expect(parsed.preferences.nickname, '星穹背词官');
      expect(parsed.preferences.pronunciationAccent, PronunciationAccent.uk);
      expect(parsed.preferences.hapticEnabled, isTrue);
      expect(parsed.preferences.selectedBookId, 'ielts');
      expect(parsed.preferences.dailyNewGoal, 45);
      expect(parsed.preferences.dailyReviewCap, 180);
      expect(parsed.preferences.bookSortMode, BookSortMode.progressDesc);
      expect(parsed.preferences.themePackId, 'obsidian_amber');

      final summary = parsed.summary;
      expect(summary.wordProgressCount, 2);
      expect(summary.dailyLogCount, 2);
      expect(summary.checkedInDaysCount, 2);
      // 1 starred word_progress + 1 pure custom_word (source_word_id == null) = 2
      expect(summary.notebookCount, 2);
      expect(summary.userPlanCount, 1);
      expect(
        summary.overviewText,
        '包含 2 个学习词条、2 天打卡记录、2 个生词收藏、1 项计划',
      );
    });

    test('formats default backup filename as hakimi_backup_YYYYMMDD_HHmm.json', () {
      final name = UserDataBackup.defaultBackupFileName(
        DateTime(2026, 12, 18, 9, 5),
      );
      expect(name, 'hakimi_backup_20261218_0905.json');
    });

    test('rejects corrupted, unsupported, or structurally invalid backup JSON', () {
      expect(
        () => UserDataBackup.parseAndValidate(''),
        throwsA(isA<BackupValidationException>()),
      );
      expect(
        () => UserDataBackup.parseAndValidate('{not valid json'),
        throwsA(isA<BackupValidationException>()),
      );
      expect(
        () => UserDataBackup.parseAndValidate('[]'),
        throwsA(isA<BackupValidationException>()),
      );
      // Wrong format identifier.
      expect(
        () => UserDataBackup.parseAndValidate(
          jsonEncode({
            'format': 'other_app',
            'schemaVersion': 1,
            'tables': {
              'word_progress': <Object>[],
              'daily_logs': <Object>[],
              'custom_words': <Object>[],
              'user_plans': <Object>[],
            },
          }),
        ),
        throwsA(isA<BackupValidationException>()),
      );
      // Unsupported future schemaVersion.
      expect(
        () => UserDataBackup.parseAndValidate(
          jsonEncode({
            'format': UserDataBackup.backupFormatId,
            'schemaVersion': 99,
            'tables': {
              'word_progress': <Object>[],
              'daily_logs': <Object>[],
              'custom_words': <Object>[],
              'user_plans': <Object>[],
            },
          }),
        ),
        throwsA(isA<BackupValidationException>()),
      );
      // Missing table list.
      expect(
        () => UserDataBackup.parseAndValidate(
          jsonEncode({
            'format': UserDataBackup.backupFormatId,
            'schemaVersion': 1,
            'tables': {
              'word_progress': <Object>[],
              'daily_logs': <Object>[],
            },
          }),
        ),
        throwsA(isA<BackupValidationException>()),
      );
      // Corrupted word_progress status violating SQLite CHECK constraint.
      expect(
        () => UserDataBackup.parseAndValidate(
          jsonEncode({
            'format': UserDataBackup.backupFormatId,
            'schemaVersion': 1,
            'tables': {
              'word_progress': [
                {
                  'word_id': 101,
                  'status': '非法状态',
                  'updated_at': '2026-12-18T00:00:00Z',
                },
              ],
              'daily_logs': <Object>[],
              'custom_words': <Object>[],
              'user_plans': <Object>[],
            },
          }),
        ),
        throwsA(isA<BackupValidationException>()),
      );
      // Missing primary key word_id.
      expect(
        () => UserDataBackup.parseAndValidate(
          jsonEncode({
            'format': UserDataBackup.backupFormatId,
            'schemaVersion': 1,
            'tables': {
              'word_progress': [
                {
                  'status': '学习中',
                  'updated_at': '2026-12-18T00:00:00Z',
                },
              ],
              'daily_logs': <Object>[],
              'custom_words': <Object>[],
              'user_plans': <Object>[],
            },
          }),
        ),
        throwsA(isA<BackupValidationException>()),
      );
    });
  });
}
