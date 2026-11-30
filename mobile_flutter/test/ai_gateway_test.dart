import 'package:flutter_test/flutter_test.dart';
import 'package:arcvault_mobile/core/academic_engines.dart';
import 'package:arcvault_mobile/models/archive_models.dart';

void main() {
  group('AppSettingsModel AI defaults & JSON roundtrip', () {
    test('defaults aiDeepThinking to true, effort to medium, and empty local path', () {
      const defaults = AppSettingsModel();
      expect(defaults.aiDeepThinking, isTrue);
      expect(defaults.aiThinkingEffort, 'medium');
      expect(defaults.aiLocalModelPath, '');

      final legacyJson = <String, dynamic>{
        'aiProvider': 'openai-compatible',
        'aiEndpoint': 'https://api.siliconflow.cn/v1',
        'aiModel': 'Qwen/Qwen2.5-7B-Instruct',
      };
      final restored = AppSettingsModel.fromJson(legacyJson);
      expect(restored.aiDeepThinking, isTrue);
      expect(restored.aiThinkingEffort, 'medium');
      expect(restored.aiLocalModelPath, '');

      final custom = restored.copyWith(
        aiLocalModelPath: '/storage/emulated/0/Models/qwen3.gguf',
        aiDeepThinking: false,
        aiThinkingEffort: 'high',
      );
      final roundtrip = AppSettingsModel.fromJson(custom.toJson());
      expect(roundtrip.aiLocalModelPath, '/storage/emulated/0/Models/qwen3.gguf');
      expect(roundtrip.aiDeepThinking, isFalse);
      expect(roundtrip.aiThinkingEffort, 'high');
    });
  });

  group('AiGateway URL normalization & deep thinking helpers', () {
    test('normalizes /v1, /v2, /v4, bare host, and /api/chat URLs', () {
      expect(
        AiGateway.normalizeChatUrl('https://api.siliconflow.cn/v1'),
        'https://api.siliconflow.cn/v1/chat/completions',
      );
      expect(
        AiGateway.normalizeChatUrl('https://qianfan.baidubce.com/v2/'),
        'https://qianfan.baidubce.com/v2/chat/completions',
      );
      expect(
        AiGateway.normalizeChatUrl('https://open.bigmodel.cn/api/paas/v4'),
        'https://open.bigmodel.cn/api/paas/v4/chat/completions',
      );
      expect(
        AiGateway.normalizeChatUrl('http://localhost:11434'),
        'http://localhost:11434/v1/chat/completions',
      );
      expect(
        AiGateway.normalizeChatUrl('http://localhost:11434/api/chat'),
        'http://localhost:11434/api/chat',
      );
    });

    test('builds provider-aware thinking fields and strips <think> tags', () {
      expect(
        AiGateway.buildThinkingRequestFields(
          'https://api.siliconflow.cn/v1/chat/completions',
          true,
          'high',
        ),
        {'enable_thinking': true, 'reasoning_effort': 'high'},
      );
      expect(
        AiGateway.buildThinkingRequestFields(
          'https://open.bigmodel.cn/api/paas/v4/chat/completions',
          false,
          'medium',
        ),
        {
          'thinking': {'type': 'disabled'},
        },
      );
      expect(
        AiGateway.buildThinkingRequestFields(
          'http://localhost:11434/api/chat',
          true,
          'medium',
        ),
        {'think': 'medium'},
      );
      expect(
        AiGateway.extractLocalModelName(r'D:\Models\Qwen3-8B.gguf'),
        'Qwen3-8B.gguf',
      );
      expect(
        AiGateway.stripThinkingTags('<think>hidden reasoning</think>\nClean Answer'),
        'Clean Answer',
      );
    });
  });

  group('SkillRegistry built-in not-but-killer CN/EN independence & asset loading', () {
    test('registers independent CN and EN built-in skills disabled by default', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final cn = SkillRegistry.builtinSkills.firstWhere((s) => s.slug == 'not-but-killer-cn');
      final en = SkillRegistry.builtinSkills.firstWhere((s) => s.slug == 'not-but-killer-en');

      expect(cn.id, isNot(en.id));
      expect(cn.language, 'zh');
      expect(en.language, 'en');
      expect(cn.enabled, isFalse);
      expect(en.enabled, isFalse);
      expect(cn.hasFullSource, isTrue);
      expect(en.hasFullSource, isTrue);
    });

    test('resolveMerged backfills both skills from legacy saved settings independently', () {
      final legacySaved = [
        SkillRegistry.builtinSkills.first.copyWith(enabled: true),
        SkillRegistry.builtinSkills
            .firstWhere((s) => s.slug == 'not-but-killer-cn')
            .copyWith(enabled: true),
      ];

      final merged = SkillRegistry.resolveMerged(legacySaved);
      final cn = merged.firstWhere((s) => s.slug == 'not-but-killer-cn');
      final en = merged.firstWhere((s) => s.slug == 'not-but-killer-en');

      expect(cn.enabled, isTrue);
      expect(en.enabled, isFalse);

      final enabled = SkillRegistry.enabledSkills(merged);
      expect(enabled.map((s) => s.slug), contains('not-but-killer-cn'));
      expect(enabled.map((s) => s.slug), isNot(contains('not-but-killer-en')));
    });

    test('loads full bundled CN and EN SKILL.md assets on demand with frontmatter stripped', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final cn = SkillRegistry.builtinSkills.firstWhere((s) => s.slug == 'not-but-killer-cn');
      final en = SkillRegistry.builtinSkills.firstWhere((s) => s.slug == 'not-but-killer-en');

      final fullCn = await SkillRegistry.loadFullInstructions(cn);
      expect(fullCn, contains('# not-but-killer-cn'));
      expect(fullCn, contains('五类禁用句型'));
      expect(fullCn, contains('七大典型学科场景改写示例'));
      expect(fullCn.startsWith('---'), isFalse);

      final fullEn = await SkillRegistry.loadFullInstructions(en);
      expect(fullEn, contains('# not-but-killer-en'));
      expect(fullEn, contains('Five Prohibited Pattern Families'));
      expect(fullEn, contains('Disciplinary Before/After Rewrite Bank'));
      expect(fullEn.startsWith('---'), isFalse);
    });

    test('applyOfflineSkillsToText cleans CN and EN not-but pivots while protecting citations & math', () {
      final cn = SkillRegistry.builtinSkills.firstWhere((s) => s.slug == 'not-but-killer-cn');
      const draft =
          r'性能提升不是因为激进缓存，而是因为无锁队列分区 [@zotero:001]。The gain is not because of caching, but because of batching for $E = mc^2$.';
      final cleaned = SkillRegistry.applyOfflineSkillsToText(draft, [cn]);

      expect(cleaned, isNot(contains('不是因为激进缓存，而是因为')));
      expect(cleaned, contains('源于'));
      expect(cleaned, isNot(contains('not because of caching, but because of')));
      expect(cleaned, contains('due to'));
      expect(cleaned, contains('[@zotero:001]'));
      expect(cleaned, contains(r'$E = mc^2$'));
    });
  });
}
