import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen/core/update/app_update_dialog.dart';
import 'package:lumen/core/update/app_update_service.dart';

void main() {
  test('ParsedAppVersion compares semver and CI build tags accurately', () {
    expect(
      ParsedAppVersion.isNewer(
        currentVersionName: '1.0.0',
        currentVersionCode: 1,
        latestTag: 'v1.0.1',
      ),
      isTrue,
    );
    expect(
      ParsedAppVersion.isNewer(
        currentVersionName: '1.0.0',
        currentVersionCode: 2,
        latestTag: 'v1.0.0-b5',
      ),
      isTrue,
    );
    expect(
      ParsedAppVersion.isNewer(
        currentVersionName: '1.0.0-uat',
        currentVersionCode: 3,
        latestTag: 'v1.0.0-uat.7',
      ),
      isTrue,
    );
    expect(
      ParsedAppVersion.isNewer(
        currentVersionName: '1.0.0',
        currentVersionCode: 1,
        latestTag: 'v1.0.0',
      ),
      isFalse,
    );
    expect(
      ParsedAppVersion.isNewer(
        currentVersionName: '1.0.0',
        currentVersionCode: 5,
        latestTag: 'v1.0.0-b5',
      ),
      isFalse,
    );
    expect(
      ParsedAppVersion.isNewer(
        currentVersionName: '1.1.0',
        currentVersionCode: 1,
        latestTag: 'v1.0.9-b99',
      ),
      isFalse,
    );
  });

  test('AppUpdateService detects newer Prod release and selects arm64 APK asset',
      () async {
    final mockClient = MockClient((request) async {
      expect(request.url.path, endsWith('/releases/latest'));
      return http.Response(
        jsonEncode({
          'tag_name': 'v1.0.1',
          'name': 'Lumen v1.0.1',
          'body': '- Queue auto-advance fix\n- Faster playback',
          'prerelease': false,
          'draft': false,
          'html_url': 'https://github.com/ZackBoyya/Lumen/releases/tag/v1.0.1',
          'assets': [
            {
              'name': 'Lumen-v1.0.1.apk',
              'browser_download_url':
                  'https://github.com/ZackBoyya/Lumen/releases/download/v1.0.1/Lumen-v1.0.1.apk',
            },
            {
              'name': 'Lumen-v1.0.1-arm64-v8a.apk',
              'browser_download_url':
                  'https://github.com/ZackBoyya/Lumen/releases/download/v1.0.1/Lumen-v1.0.1-arm64-v8a.apk',
            },
          ],
        }),
        200,
      );
    });

    final service = AppUpdateService(
      client: mockClient,
      isUatOverride: false,
      versionReader: () async => (versionName: '1.0.0', versionCode: 1),
    );

    final update = await service.checkForUpdate();
    expect(update, isNotNull);
    expect(update!.latestTag, equals('v1.0.1'));
    expect(update.currentVersionLabel, equals('v1.0.0'));
    expect(update.downloadUrl, endsWith('Lumen-v1.0.1-arm64-v8a.apk'));
    expect(update.isPrerelease, isFalse);
  });

  test('AppUpdateService detects newer UAT prerelease and ignores up-to-date builds',
      () async {
    final mockClient = MockClient((request) async {
      expect(request.url.path, endsWith('/releases'));
      return http.Response(
        jsonEncode([
          {
            'tag_name': 'v1.0.0-uat.9',
            'name': 'Lumen UAT v1.0.0-uat.9',
            'body': 'UAT build 9',
            'prerelease': true,
            'draft': false,
            'html_url':
                'https://github.com/ZackBoyya/Lumen/releases/tag/v1.0.0-uat.9',
            'assets': [
              {
                'name': 'Lumen-UAT-v1.0.0-uat.9.apk',
                'browser_download_url':
                    'https://github.com/ZackBoyya/Lumen/releases/download/v1.0.0-uat.9/Lumen-UAT-v1.0.0-uat.9.apk',
              },
            ],
          },
        ]),
        200,
      );
    });

    final outdatedUat = AppUpdateService(
      client: mockClient,
      isUatOverride: true,
      versionReader: () async => (versionName: '1.0.0-uat', versionCode: 4),
    );
    final update = await outdatedUat.checkForUpdate();
    expect(update, isNotNull);
    expect(update!.latestTag, equals('v1.0.0-uat.9'));
    expect(update.isPrerelease, isTrue);

    final upToDateUat = AppUpdateService(
      client: mockClient,
      isUatOverride: true,
      versionReader: () async => (versionName: '1.0.0-uat', versionCode: 9),
    );
    expect(await upToDateUat.checkForUpdate(), isNull);
  });

  testWidgets('AppUpdateDialog displays update info and triggers download callback',
      (tester) async {
    String? openedUrl;
    const info = AppUpdateInfo(
      currentVersionLabel: 'v1.0.0',
      latestTag: 'v1.0.1',
      releaseTitle: 'Lumen v1.0.1',
      releaseNotes: 'Queue playback improvements and stability fixes.',
      downloadUrl:
          'https://github.com/ZackBoyya/Lumen/releases/download/v1.0.1/Lumen-v1.0.1-arm64-v8a.apk',
      releasePageUrl: 'https://github.com/ZackBoyya/Lumen/releases/tag/v1.0.1',
      isPrerelease: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => AppUpdateDialog.show(
                  context,
                  info,
                  onOpenUrl: (url) async {
                    openedUrl = url;
                    return true;
                  },
                ),
                child: const Text('Trigger'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    expect(find.text('Update Available'), findsOneWidget);
    expect(find.text('v1.0.0'), findsOneWidget);
    expect(find.text('v1.0.1'), findsOneWidget);
    expect(find.textContaining('Queue playback improvements'), findsOneWidget);

    await tester.tap(find.text('Download Update'));
    await tester.pumpAndSettle();

    expect(openedUrl, equals(info.downloadUrl));
  });
}
