import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/audio_visualizer_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('visualizer defaults on and persists toggle', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();
    expect(settings.visualizerEnabled, isTrue);

    await settings.setVisualizerEnabled(false);
    expect(settings.visualizerEnabled, isFalse);

    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.visualizerEnabled, isFalse);

    await reloaded.setVisualizerEnabled(true);
    final again = DwaniSettingsProvider();
    await again.load();
    expect(again.visualizerEnabled, isTrue);
  });

  test('stopping visualizer clears frame and permission flag', () async {
    final service = AudioVisualizerService.instance;
    service.debugEmitFrame(
      VisualizerFrame(
        bands: List<double>.filled(VisualizerFrame.bandCount, 0.9),
        beat: 0.8,
        level: 0.9,
        isLiveAudio: true,
      ),
    );
    service.needsPermission.value = true;
    await service.stop();
    expect(service.frame.value.level, 0);
    expect(service.needsPermission.value, isFalse);
    expect(service.isNativeActive, isFalse);
  });
}
