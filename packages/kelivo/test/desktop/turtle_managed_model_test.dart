import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/models/conversation.dart';
import 'package:Kelivo/core/providers/settings_provider.dart';
import 'package:Kelivo/features/home/utils/model_display_helper.dart';

import '../support/business_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'managed model overrides saved choices without persisting its token',
    () async {
      final harness = await createBusinessTestHarness();
      final settings = SettingsProvider(
        harness.preferences,
        managedModel: () => ProviderConfig.defaultsFor('OpenAI').copyWith(
          id: 'Turtle',
          enabled: true,
          apiKey: 'session-token',
          models: const ['turtle-1.0-telos'],
        ),
      );
      addTearDown(settings.dispose);
      await settings.loaded;
      final conversation = Conversation(
        title: 'old',
        chatModelProvider: 'Old',
        chatModelId: 'old-model',
      );
      final model = resolveChatModel(settings, conversation: conversation);
      expect(model.providerKey, 'Turtle');
      expect(model.modelId, 'turtle-1.0-telos');
      await settings.setCurrentModel('Old', 'old-model');
      await settings.setProviderConfig(
        'Old',
        ProviderConfig.defaultsFor('Old'),
      );
      expect(settings.providerConfigs.keys, ['Turtle']);
      expect(
        harness.preferences.getString('selected_model_v1'),
        isNot(contains('session-token')),
      );
      expect(
        harness.preferences.getString('provider_configs_v1'),
        isNot(contains('session-token')),
      );
    },
  );
}

