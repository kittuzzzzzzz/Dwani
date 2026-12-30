import 'package:dwani_music/services/home_widget_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('widget kinds keep stable wire ids', () {
    expect(DwaniAppWidgetKind.player.wireId, 'player');
    expect(DwaniAppWidgetKind.mini.wireId, 'mini');
    expect(DwaniAppWidgetKind.player.subtitle, contains('queue'));
    expect(DwaniAppWidgetKind.mini.subtitle, contains('like'));
  });

  test('openQueue action routes to callback', () async {
    final hw = HomeWidgetService.instance;
    var opened = 0;
    hw.onOpenQueueRequested = () async => opened++;
    addTearDown(() => hw.onOpenQueueRequested = null);
    await hw.debugHandleWidgetAction('openQueue');
    expect(opened, 1);
    // Unknown actions are ignored, not crashes.
    await hw.debugHandleWidgetAction('bogus');
    expect(opened, 1);
  });

  test('consumePendingOpenQueue reads platform flag once', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('com.music.dwani.dwani_music/app_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var pending = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'consumePendingOpenQueue') {
        final value = pending;
        pending = false;
        return value;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final hw = HomeWidgetService.instance;
    expect(await hw.consumePendingOpenQueue(), isTrue);
    expect(await hw.consumePendingOpenQueue(), isFalse);
  });
}
