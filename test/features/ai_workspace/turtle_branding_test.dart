import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/l10n/app_localizations_en.dart';
import 'package:Kelivo/l10n/app_localizations_zh.dart';

void main() {
  test('Turtle branding appears in app and recovery messages', () {
    final zh = AppLocalizationsZh();
    final en = AppLocalizationsEn();
    for (final l10n in [zh, en]) {
      expect(l10n.aboutPageAppName, 'Turtle');
      expect(l10n.backupPageRestartContent, contains('Turtle'));
      expect(l10n.backgroundTaskTitle, contains('Turtle'));
    }
  });

  test('the original backup format remains identifiable', () {
    expect(
      AppLocalizationsZh().backupPageImportFromOtherAppsSubtitle,
      contains('Kelivo'),
    );
  });
}
