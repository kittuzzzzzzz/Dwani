import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/widgets/background_album_art.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongItem _song(String thumb) => SongItem(
  videoId: 'abc',
  title: 'Song',
  artists: const [],
  thumbnailUrl: thumb,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('blur clamping', () {
    expect(BackgroundAlbumArt.clampBlur(-5), 0);
    expect(BackgroundAlbumArt.clampBlur(28), 28);
    expect(BackgroundAlbumArt.clampBlur(999), 60);
    expect(
      BackgroundAlbumArt.clampBlur(double.nan),
      BackgroundAlbumArt.defaultBlurSigma,
    );
  });

  test('settings default on and persist toggle + blur', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();
    expect(settings.backgroundAlbumArtEnabled, isTrue);
    expect(
      settings.backgroundAlbumArtBlur,
      BackgroundAlbumArt.defaultBlurSigma,
    );

    await settings.setBackgroundAlbumArtEnabled(false);
    await settings.setBackgroundAlbumArtBlur(45);

    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.backgroundAlbumArtEnabled, isFalse);
    expect(reloaded.backgroundAlbumArtBlur, 45);

    await reloaded.setBackgroundAlbumArtBlur(500);
    expect(reloaded.backgroundAlbumArtBlur, 60);
  });

  testWidgets('renders blurred layer for artwork, nothing without', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox.expand(
          child: BackgroundAlbumArt(song: _song('https://example.com/art.jpg')),
        ),
      ),
    );
    expect(find.byType(BackgroundAlbumArt), findsOneWidget);
    expect(find.byType(ImageFiltered), findsOneWidget);
    expect(find.byType(AnimatedSwitcher), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox.expand(child: BackgroundAlbumArt(song: _song(''))),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(ImageFiltered), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox.expand(child: BackgroundAlbumArt(song: null)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(ImageFiltered), findsNothing);
  });
}
