import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/services/audio_metadata_tagger.dart';
import 'package:dwani_music/services/download_service.dart';
import 'package:dwani_music/services/ytmusic_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Minimal valid 1x1 JPEG header bytes (SOI + APP0 + SOF0 1x1 + EOI);
// taggers only embed the bytes, players decode them.
final jpegArt = Uint8List.fromList([
  0xFF,
  0xD8,
  0xFF,
  0xE0,
  0x00,
  0x10,
  0x4A,
  0x46,
  0x49,
  0x46,
  0x00,
  0x01,
  0x01,
  0x00,
  0x00,
  0x01,
  0x00,
  0x01,
  0x00,
  0x00,
  0xFF,
  0xC0,
  0x00,
  0x0B,
  0x08,
  0x00,
  0x01,
  0x00,
  0x01,
  0x01,
  0x01,
  0x11,
  0x00,
  0xFF,
  0xD9,
]);

AudioFileMetadata meta({bool art = true}) => AudioFileMetadata(
  title: 'മഴയത്തെ കുട',
  artist: 'Sonu & Friends',
  album: 'Kutty Stories',
  artworkBytes: art ? jpegArt : null,
  artworkMimeType: art ? 'image/jpeg' : null,
);

bool containsBytes(Uint8List haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

Uint8List u32be(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v);
Uint8List u32le(int v) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);

Uint8List mp4Box(String type, List<int> payload) => Uint8List.fromList([
  ...u32be(8 + payload.length),
  ...type.codeUnits,
  ...payload,
]);

void main() {
  group('MP3 ID3v2', () {
    test('prepends TIT2/TPE1/TALB/APIC, keeps audio intact', () {
      final audio = Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00, 1, 2, 3, 4]);
      final tagged = tagAudioBytes(audio, meta(), extension: 'mp3')!;
      expect(String.fromCharCodes(tagged.sublist(0, 3)), 'ID3');
      for (final frame in ['TIT2', 'TPE1', 'TALB', 'APIC']) {
        expect(containsBytes(tagged, frame.codeUnits), isTrue, reason: frame);
      }
      expect(containsBytes(tagged, jpegArt), isTrue);
      expect(tagged.sublist(tagged.length - audio.length), audio);
    });

    test('replaces an existing ID3 tag instead of stacking', () {
      final audio = Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00, 9, 9]);
      final once = tagAudioBytes(audio, meta(), extension: 'mp3')!;
      final twice = tagAudioBytes(once, meta(), extension: 'mp3')!;
      expect(twice.length, once.length);
    });
  });

  group('FLAC', () {
    Uint8List flacFile() {
      final streamInfo = Uint8List(34);
      final out = BytesBuilder()
        ..add('fLaC'.codeUnits)
        ..addByte(0x80) // last block, STREAMINFO
        ..add([0, 0, 34])
        ..add(streamInfo)
        ..add([0xFF, 0xF8, 1, 2, 3]); // fake frame
      return out.toBytes();
    }

    test('adds Vorbis comment + PICTURE block, audio preserved', () {
      final tagged = tagAudioBytes(flacFile(), meta(), extension: 'flac')!;
      expect(containsBytes(tagged, utf8.encode('TITLE=മഴയത്തെ കുട')), isTrue);
      expect(
        containsBytes(tagged, utf8.encode('ARTIST=Sonu & Friends')),
        isTrue,
      );
      expect(containsBytes(tagged, utf8.encode('ALBUM=Kutty Stories')), isTrue);
      expect(containsBytes(tagged, jpegArt), isTrue);
      // Walk blocks: STREAMINFO, COMMENT(4), PICTURE(6, last).
      var offset = 4;
      final types = <int>[];
      var last = false;
      while (!last) {
        last = (tagged[offset] & 0x80) != 0;
        types.add(tagged[offset] & 0x7F);
        final len =
            (tagged[offset + 1] << 16) |
            (tagged[offset + 2] << 8) |
            tagged[offset + 3];
        offset += 4 + len;
      }
      expect(types, [0, 4, 6]);
      expect(tagged.sublist(offset), [0xFF, 0xF8, 1, 2, 3]);
    });

    test('re-tagging does not duplicate blocks', () {
      final once = tagAudioBytes(flacFile(), meta(), extension: 'flac')!;
      final twice = tagAudioBytes(once, meta(), extension: 'flac')!;
      expect(twice.length, once.length);
    });
  });

  group('M4A/MP4', () {
    Uint8List m4aFile({required bool moovFirst}) {
      final ftyp = mp4Box('ftyp', [
        ...'M4A '.codeUnits,
        ...u32be(0),
        ...'M4A '.codeUnits,
      ]);
      final stco = mp4Box('stco', [...u32be(0), ...u32be(1), ...u32be(0)]);
      final stbl = mp4Box('stbl', stco);
      final minf = mp4Box('minf', stbl);
      final mdia = mp4Box('mdia', minf);
      final trak = mp4Box('trak', mdia);
      final moov = mp4Box('moov', trak);
      final mdat = mp4Box('mdat', [1, 2, 3, 4, 5, 6, 7, 8]);
      // Patch stco to point at the mdat payload.
      final bytes = BytesBuilder()
        ..add(ftyp)
        ..add(moovFirst ? moov : mdat)
        ..add(moovFirst ? mdat : moov);
      final file = bytes.toBytes();
      final mdatPayload = moovFirst
          ? ftyp.length + moov.length + 8
          : ftyp.length + 8;
      final stcoPos = _indexOf(file, 'stco'.codeUnits);
      file.buffer.asByteData().setUint32(stcoPos + 4 + 8, mdatPayload);
      return file;
    }

    test('moov before mdat: ilst added and stco offset adjusted', () {
      final file = m4aFile(moovFirst: true);
      final oldStcoPos = _indexOf(file, 'stco'.codeUnits);
      final oldOffset = ByteData.sublistView(file).getUint32(oldStcoPos + 12);
      final tagged = tagAudioBytes(file, meta(), extension: 'm4a')!;
      for (final atom in ['udta', 'meta', 'ilst', 'covr']) {
        expect(containsBytes(tagged, atom.codeUnits), isTrue, reason: atom);
      }
      expect(containsBytes(tagged, [0xA9, ...'nam'.codeUnits]), isTrue);
      expect(containsBytes(tagged, utf8.encode('മഴയത്തെ കുട')), isTrue);
      expect(containsBytes(tagged, jpegArt), isTrue);
      final newStcoPos = _indexOf(tagged, 'stco'.codeUnits);
      final newOffset = ByteData.sublistView(tagged).getUint32(newStcoPos + 12);
      final delta = tagged.length - file.length;
      expect(delta, greaterThan(0));
      expect(newOffset, oldOffset + delta);
      // The adjusted offset still lands on the mdat payload.
      expect(tagged.sublist(newOffset, newOffset + 8), [
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        8,
      ]);
    });

    test('moov after mdat: stco offset unchanged', () {
      final file = m4aFile(moovFirst: false);
      final oldOffset = ByteData.sublistView(file)
          .getUint32(_indexOf(file, 'stco'.codeUnits) + 12);
      final tagged = tagAudioBytes(file, meta(), extension: 'm4a')!;
      final newOffset = ByteData.sublistView(tagged)
          .getUint32(_indexOf(tagged, 'stco'.codeUnits) + 12);
      expect(newOffset, oldOffset);
      expect(containsBytes(tagged, 'covr'.codeUnits), isTrue);
    });

    test('corrupt mp4 returns null', () {
      final junk = Uint8List.fromList([...u32be(9999), ...'ftyp'.codeUnits, 1]);
      expect(tagAudioBytes(junk, meta(), extension: 'm4a'), isNull);
    });
  });

  group('OGG Opus', () {
    Uint8List oggPage({
      required int sequence,
      required int granule,
      required int headerType,
      required List<Uint8List> packets,
    }) {
      final segments = <int>[];
      final data = BytesBuilder();
      for (final packet in packets) {
        var left = packet.length;
        while (left >= 255) {
          segments.add(255);
          left -= 255;
        }
        segments.add(left);
        data.add(packet);
      }
      final header = BytesBuilder()
        ..add('OggS'.codeUnits)
        ..addByte(0)
        ..addByte(headerType)
        ..add(
          Uint8List(8)..buffer.asByteData().setInt64(0, granule, Endian.little),
        )
        ..add(u32le(42)) // serial
        ..add(u32le(sequence))
        ..add(u32le(0)) // crc placeholder (parser does not verify input)
        ..addByte(segments.length)
        ..add(segments);
      return Uint8List.fromList([...header.toBytes(), ...data.toBytes()]);
    }

    Uint8List opusFile() {
      final head = Uint8List.fromList([...'OpusHead'.codeUnits, 1, 2, 0, 0]);
      final tags = BytesBuilder()
        ..add('OpusTags'.codeUnits)
        ..add(u32le(6))
        ..add('vendor'.codeUnits)
        ..add(u32le(0));
      final audio = Uint8List.fromList(List<int>.filled(100, 0xAB));
      return Uint8List.fromList([
        ...oggPage(sequence: 0, granule: 0, headerType: 0x02, packets: [head]),
        ...oggPage(
          sequence: 1,
          granule: 0,
          headerType: 0,
          packets: [tags.toBytes()],
        ),
        ...oggPage(
          sequence: 2,
          granule: 48000,
          headerType: 0x04,
          packets: [audio],
        ),
      ]);
    }

    test('comment packet gains fields + picture, pages reframed', () {
      final tagged = tagAudioBytes(opusFile(), meta(), extension: 'ogg')!;
      expect(containsBytes(tagged, utf8.encode('TITLE=മഴയത്തെ കുട')), isTrue);
      expect(
        containsBytes(tagged, utf8.encode('METADATA_BLOCK_PICTURE=')),
        isTrue,
      );
      // Audio packet bytes survive.
      expect(containsBytes(tagged, List<int>.filled(100, 0xAB)), isTrue);
      // Every page has a valid CRC and sequential numbering.
      var offset = 0;
      var sequence = 0;
      while (offset < tagged.length) {
        expect(
          String.fromCharCodes(tagged.sublist(offset, offset + 4)),
          'OggS',
        );
        final segCount = tagged[offset + 26];
        var pageLen = 27 + segCount;
        for (var i = 0; i < segCount; i++) {
          pageLen += tagged[offset + 27 + i];
        }
        final page = Uint8List.fromList(
          tagged.sublist(offset, offset + pageLen),
        );
        final storedCrc = ByteData.sublistView(page)
            .getUint32(22, Endian.little);
        page.buffer.asByteData().setUint32(22, 0, Endian.little);
        expect(_oggCrc(page), storedCrc, reason: 'page $sequence crc');
        expect(
          ByteData.sublistView(tagged).getUint32(offset + 18, Endian.little),
          sequence,
        );
        sequence++;
        offset += pageLen;
      }
      expect(offset, tagged.length);
    });
  });

  group('WAV', () {
    test('appends id3 chunk and fixes RIFF size', () {
      final fmt = BytesBuilder()
        ..add('fmt '.codeUnits)
        ..add(u32le(16))
        ..add(Uint8List(16));
      final data = BytesBuilder()
        ..add('data'.codeUnits)
        ..add(u32le(4))
        ..add([1, 2, 3, 4]);
      final body = BytesBuilder()
        ..add('WAVE'.codeUnits)
        ..add(fmt.toBytes())
        ..add(data.toBytes());
      final bodyBytes = body.toBytes();
      final file = Uint8List.fromList([
        ...'RIFF'.codeUnits,
        ...u32le(bodyBytes.length),
        ...bodyBytes,
      ]);
      final tagged = tagAudioBytes(file, meta(), extension: 'wav')!;
      expect(containsBytes(tagged, 'id3 '.codeUnits), isTrue);
      expect(containsBytes(tagged, 'APIC'.codeUnits), isTrue);
      expect(
        ByteData.sublistView(tagged).getUint32(4, Endian.little),
        tagged.length - 8,
      );
    });
  });

  group('WebM', () {
    test('appends Tags + Attachments to scannable segment', () {
      List<int> vintSize(int v) => [0x80 | v];
      List<int> element(List<int> id, List<int> payload) => [
        ...id,
        ...vintSize(payload.length),
        ...payload,
      ];
      final ebml = element([0x1A, 0x45, 0xDF, 0xA3], [0x42, 0x86, 0x81, 0x01]);
      final info = element(
        [0x15, 0x49, 0xA9, 0x66],
        [0x2A, 0xD7, 0xB1, 0x84, 0, 0, 0, 0],
      );
      final cluster = element([0x1F, 0x43, 0xB6, 0x75], [0xE7, 0x81, 0x00]);
      final segmentPayload = [...info, ...cluster];
      final segment = element([0x18, 0x53, 0x80, 0x67], segmentPayload);
      final file = Uint8List.fromList([...ebml, ...segment]);

      final tagged = tagAudioBytes(file, meta(), extension: 'webm')!;
      expect(containsBytes(tagged, [0x12, 0x54, 0xC3, 0x67]), isTrue); // Tags
      expect(
        containsBytes(tagged, [0x19, 0x41, 0xA4, 0x69]),
        isTrue,
      ); // Attachments
      expect(containsBytes(tagged, utf8.encode('TITLE')), isTrue);
      expect(containsBytes(tagged, jpegArt), isTrue);
      expect(tagged.length, greaterThan(file.length));
      // Re-tagging is a no-op (no duplicate growth).
      final again = tagAudioBytes(tagged, meta(), extension: 'webm')!;
      expect(again.length, tagged.length);
    });

    test('unknown-size cluster is left untouched (null)', () {
      final ebml = [0x1A, 0x45, 0xDF, 0xA3, 0x84, 0x42, 0x86, 0x81, 0x01];
      // Segment unknown size, Cluster unknown size.
      final file = Uint8List.fromList([
        ...ebml,
        0x18,
        0x53,
        0x80,
        0x67,
        0xFF,
        0x1F,
        0x43,
        0xB6,
        0x75,
        0xFF,
        1,
        2,
        3,
        4,
      ]);
      expect(tagAudioBytes(file, meta(), extension: 'webm'), isNull);
    });
  });

  test('unsupported / garbage returns null', () {
    expect(tagAudioBytes(Uint8List.fromList([1, 2, 3]), meta()), isNull);
    expect(
      tagAudioBytes(Uint8List.fromList(List<int>.filled(64, 7)), meta()),
      isNull,
    );
  });

  test('text-only tagging without artwork works', () {
    final audio = Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00, 1]);
    final tagged = tagAudioBytes(audio, meta(art: false), extension: 'mp3')!;
    expect(containsBytes(tagged, 'TIT2'.codeUnits), isTrue);
    expect(containsBytes(tagged, 'APIC'.codeUnits), isFalse);
  });

  group('DownloadService embedding', () {
    late Directory tempDir;
    late DownloadService dl;

    Uint8List minimalM4a() {
      final ftyp = mp4Box('ftyp', [
        ...'M4A '.codeUnits,
        ...u32be(0),
        ...'M4A '.codeUnits,
      ]);
      final moov = mp4Box('moov', mp4Box('mvhd', Uint8List(32)));
      final mdat = mp4Box('mdat', List<int>.filled(64, 3));
      return Uint8List.fromList([...ftyp, ...moov, ...mdat]);
    }

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      dl = DownloadService.instance;
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('spotune_tag_test_');
      await dl.clearAllDownloads();
      dl.debugDirectoryProvider = () async => tempDir;
      dl.debugStreamResolver = (s, quality) async => const AudioStreamInfo(
        url: 'https://cdn.example/track.m4a',
        headers: {},
        mimeType: 'audio/mp4',
      );
      dl.debugClient = MockClient((req) async {
        if (req.url.host == 'img.example') {
          return http.Response.bytes(jpegArt, 200);
        }
        final body = minimalM4a();
        return http.Response.bytes(
          body,
          200,
          headers: {'content-length': '${body.length}'},
        );
      });
    });

    tearDown(() async {
      dl.debugDirectoryProvider = null;
      dl.debugStreamResolver = null;
      dl.debugClient = null;
      dl.debugEmbedMetadata = null;
      await dl.clearAllDownloads();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    SongItem taggedSong(String id) => SongItem(
      videoId: id,
      title: 'Mazha Song',
      artists: const [ArtistRef(name: 'Sonu')],
      album: const AlbumRef(name: 'Kutty Stories'),
      thumbnailUrl: 'https://img.example/cover.jpg',
      durationSeconds: 200,
    );

    test('download embeds cover art + metadata, size updated', () async {
      final entry = await dl.downloadSong(taggedSong('tagme'));
      final bytes = await File(entry.filePath).readAsBytes();
      expect(containsBytes(bytes, 'covr'.codeUnits), isTrue);
      expect(containsBytes(bytes, utf8.encode('Mazha Song')), isTrue);
      expect(containsBytes(bytes, jpegArt), isTrue);
      expect(entry.fileSizeBytes, bytes.length);
    });

    test('toggle off leaves file untouched', () async {
      dl.debugEmbedMetadata = false;
      final entry = await dl.downloadSong(taggedSong('notag'));
      final bytes = await File(entry.filePath).readAsBytes();
      expect(bytes, minimalM4a());
    });

    test('retagExistingDownloads fixes old files', () async {
      dl.debugEmbedMetadata = false;
      final entry = await dl.downloadSong(taggedSong('oldfile'));
      dl.debugEmbedMetadata = null;
      final result = await dl.retagExistingDownloads();
      expect(result.total, 1);
      expect(result.tagged, 1);
      final bytes = await File(entry.filePath).readAsBytes();
      expect(containsBytes(bytes, 'covr'.codeUnits), isTrue);
      expect(dl.getEntry('oldfile')!.fileSizeBytes, bytes.length);
    });
  });
}

int _indexOf(Uint8List haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}

int _oggCrc(Uint8List data) {
  var crc = 0;
  for (final b in data) {
    crc ^= b << 24;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 0x80000000) != 0
          ? ((crc << 1) ^ 0x04C11DB7) & 0xFFFFFFFF
          : (crc << 1) & 0xFFFFFFFF;
    }
  }
  return crc;
}
