import 'package:material_ui/material_ui.dart';

import '../services/stats_share.dart';

/// The shareable "my month in music" image card. Fixed logical size
/// (360×540, 2:3) and self-contained colours/artwork so a
/// RepaintBoundary capture looks identical regardless of app theme
/// or network state.
class StatsShareCard extends StatelessWidget {
  final StatsShareData data;

  const StatsShareCard({super.key, required this.data});

  static const double cardWidth = 360;
  static const double cardHeight = 540;

  static const _cyan = Color(0xFF42E8FF);
  static const _pink = Color(0xFFFF3B9A);
  static const _purple = Color(0xFF9F5BFF);

  @override
  Widget build(BuildContext context) {
    // Fixed-size share image: ignore the device text scale so the
    // captured card never overflows its frame.
    return MediaQuery.withNoTextScaling(
      child: Container(
      width: cardWidth,
      height: cardHeight,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF141B3D), Color(0xFF0B1026), Color(0xFF2A0E35)],
        ),
      ),
      child: Stack(
        children: [
          // Aurora glows.
          Positioned(
            top: -70,
            right: -50,
            child: _glow(_pink, 190),
          ),
          Positioned(
            bottom: -80,
            left: -60,
            child: _glow(_cyan, 210),
          ),
          Positioned(
            top: 150,
            left: -90,
            child: _glow(_purple, 170),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        gradient: const LinearGradient(
                          colors: [_cyan, _purple, _pink],
                        ),
                      ),
                      child: const Icon(
                        Icons.graphic_eq_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Spotune',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const Text(
                  'MY MONTH IN MUSIC',
                  style: TextStyle(
                    color: _cyan,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  data.monthLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _stat(
                        '${data.plays}',
                        data.plays == 1 ? 'play' : 'plays',
                      ),
                    ),
                    Expanded(
                      child: _stat(data.listeningTimeLabel, 'listening'),
                    ),
                    Expanded(
                      child: _stat(
                        '${data.uniqueSongs}',
                        data.uniqueSongs == 1 ? 'song' : 'songs',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _highlight(
                  icon: Icons.music_note_rounded,
                  color: _pink,
                  label: 'TOP SONG',
                  value: data.topSongTitle ?? '—',
                  detail: data.topSongTitle == null
                      ? 'No plays this month'
                      : '${data.topSongArtist ?? ''}'
                          '${data.topSongPlays > 0 ? ' • ${data.topSongPlays} ${data.topSongPlays == 1 ? 'play' : 'plays'}' : ''}',
                ),
                const SizedBox(height: 12),
                _highlight(
                  icon: Icons.mic_rounded,
                  color: _cyan,
                  label: 'TOP ARTIST',
                  value: data.topArtist ?? '—',
                  detail: data.topArtist == null
                      ? 'No plays this month'
                      : '${data.topArtistPlays} '
                          '${data.topArtistPlays == 1 ? 'play' : 'plays'}',
                ),
                const Spacer(),
                Row(
                  children: [
                    const Icon(
                      Icons.headphones_rounded,
                      color: Colors.white54,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Made with Spotune',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _glow(Color color, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: 0.42),
            color.withValues(alpha: 0),
          ],
        ),
      ),
    );
  }

  Widget _stat(String value, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 25,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _highlight({
    required IconData icon,
    required Color color,
    required String label,
    required String value,
    required String detail,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.white.withValues(alpha: 0.08),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: color.withValues(alpha: 0.20),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (detail.trim().isNotEmpty)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 12.5,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
