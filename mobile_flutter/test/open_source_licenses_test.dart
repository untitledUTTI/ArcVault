import 'package:flutter_test/flutter_test.dart';
import 'package:arcvault_mobile/core/open_source_licenses.dart';

void main() {
  test('kOpenSourceProjects covers Flutter dependencies, fonts, and skills with valid metadata', () {
    expect(kOpenSourceProjects.length, greaterThanOrEqualTo(25));
    final ids = <String>{};
    for (final item in kOpenSourceProjects) {
      expect(item.id.trim(), isNotEmpty);
      expect(ids.add(item.id), isTrue);
      expect(item.name.trim(), isNotEmpty);
      expect(item.author.trim(), isNotEmpty);
      expect(item.license.trim(), isNotEmpty);
      expect(item.descriptionZh.trim(), isNotEmpty);
      expect(item.descriptionEn.trim(), isNotEmpty);
      expect(item.url.startsWith('https://'), isTrue);
    }

    expect(ids.containsAll([
      'flutter',
      'diff_match_patch',
      'http',
      'qr_flutter',
      'mobile_scanner',
      'image',
      'local_auth',
      'file_picker',
      'image_picker',
      'share_plus',
      'path_provider_shared_preferences',
      'permission_handler',
      'intl_uuid',
      'blader_humanizer',
      'academic_humanizer',
      'anti_defensive_writing',
      'humanizer_zh',
      'stop_slop',
      'not_but_killer',
      'flutter_lints',
    ]), isTrue);
  });
}
