import 'dart:convert';
import 'dart:typed_data';

/// Pure-Dart embedded metadata writer for downloaded audio files.
///
/// Writes title/artist/album plus front-cover artwork into the container
/// formats Spotune actually downloads:
///  * MP3  — ID3v2.3 (TIT2/TPE1/TALB/APIC)
///  * M4A/MP4 — iTunes-style `moov/udta/meta/ilst` (©nam/©ART/©alb/covr),
///    adjusting `stco`/`co64` chunk offsets when `moov` precedes `mdat`
///  * FLAC — Vorbis comment + PICTURE metadata block
///  * OGG (Opus/Vorbis) — comment packet rewrite + page re-framing/CRC
///  * WAV  — RIFF `id3 ` chunk containing an ID3v2 tag
///  * WebM — Matroska Tags + Attachments appended inside the Segment,
///    only when the Segment layout is fully scannable (known sizes);
///    otherwise the file is left untouched.
///
/// Every writer validates structure first and returns null on anything it
/// does not fully understand, so a tagging failure can never corrupt a
/// download — the caller simply keeps the original file.
class AudioFileMetadata {
  final String title;
  final String artist;
  final String? album;
  final Uint8List? artworkBytes;
  final String? artworkMimeType;

  const AudioFileMetadata({
    required this.title,
    required this.artist,
    this.album,
    this.artworkBytes,
    this.artworkMimeType,
  });

  bool get hasArtwork =>
      artworkBytes != null &&
      artworkBytes!.isNotEmpty &&
      artworkMimeType != null;
}

enum AudioTagFormat { mp3, m4a, flac, ogg, wav, webm, unsupported }

/// Sniffs [bytes] (magic first, then extension/mime hints).
AudioTagFormat detectAudioTagFormat(
  Uint8List bytes, {
  String? extension,
  String? mimeType,
}) {
  bool startsWith(List<int> sig, [int offset = 0]) {
    if (bytes.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (bytes[offset + i] != sig[i]) return false;
    }
    return true;
  }

  if (startsWith('fLaC'.codeUnits)) return AudioTagFormat.flac;
  if (startsWith('OggS'.codeUnits)) return AudioTagFormat.ogg;
  if (startsWith('RIFF'.codeUnits) && startsWith('WAVE'.codeUnits, 8)) {
    return AudioTagFormat.wav;
  }
  if (startsWith([0x1A, 0x45, 0xDF, 0xA3])) return AudioTagFormat.webm;
  if (startsWith('ID3'.codeUnits)) return AudioTagFormat.mp3;
  // MP4 family: box type at offset 4.
  if (bytes.length >= 12) {
    final type = String.fromCharCodes(bytes.sublist(4, 8));
    if (type == 'ftyp' || type == 'moov' || type == 'mdat' || type == 'free') {
      return AudioTagFormat.m4a;
    }
  }
  // MPEG audio frame sync.
  if (bytes.length >= 2 && bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0) {
    return AudioTagFormat.mp3;
  }
  final ext = (extension ?? '').toLowerCase().replaceAll('.', '');
  final mime = (mimeType ?? '').toLowerCase();
  if (ext == 'mp3' || mime.contains('mpeg')) return AudioTagFormat.mp3;
  if (ext == 'flac' || mime.contains('flac')) return AudioTagFormat.flac;
  if (ext == 'ogg' || ext == 'opus' || mime.contains('ogg')) {
    return AudioTagFormat.ogg;
  }
  if (ext == 'wav' || mime.contains('wav')) return AudioTagFormat.wav;
  if (ext == 'webm' || mime.contains('webm')) return AudioTagFormat.webm;
  if (ext == 'm4a' || ext == 'mp4' || mime.contains('mp4')) {
    return AudioTagFormat.m4a;
  }
  return AudioTagFormat.unsupported;
}

/// Returns tagged bytes, or null when the format is unsupported or the
/// file structure is not understood well enough to rewrite safely.
Uint8List? tagAudioBytes(
  Uint8List bytes,
  AudioFileMetadata metadata, {
  String? extension,
  String? mimeType,
}) {
  try {
    switch (detectAudioTagFormat(
      bytes,
      extension: extension,
      mimeType: mimeType,
    )) {
      case AudioTagFormat.mp3:
        return _tagMp3(bytes, metadata);
      case AudioTagFormat.m4a:
        return _tagMp4(bytes, metadata);
      case AudioTagFormat.flac:
        return _tagFlac(bytes, metadata);
      case AudioTagFormat.ogg:
        return _tagOgg(bytes, metadata);
      case AudioTagFormat.wav:
        return _tagWav(bytes, metadata);
      case AudioTagFormat.webm:
        return _tagWebm(bytes, metadata);
      case AudioTagFormat.unsupported:
        return null;
    }
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

Uint8List _u32be(int v) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, v & 0xFFFFFFFF);
Uint8List _u32le(int v) =>
    Uint8List(4)
      ..buffer.asByteData().setUint32(0, v & 0xFFFFFFFF, Endian.little);
int _readU32be(Uint8List b, int o) =>
    ByteData.sublistView(b, o, o + 4).getUint32(0);
int _readU32le(Uint8List b, int o) =>
    ByteData.sublistView(b, o, o + 4).getUint32(0, Endian.little);

/// (width, height) for JPEG/PNG artwork, (0, 0) when unknown — both FLAC
/// PICTURE and OGG METADATA_BLOCK_PICTURE allow 0 for unknown.
(int, int) imageDimensions(Uint8List img) {
  try {
    // PNG IHDR.
    if (img.length >= 24 &&
        img[0] == 0x89 &&
        img[1] == 0x50 &&
        img[2] == 0x4E &&
        img[3] == 0x47) {
      return (_readU32be(img, 16), _readU32be(img, 20));
    }
    // JPEG SOF0/SOF2 scan.
    if (img.length >= 4 && img[0] == 0xFF && img[1] == 0xD8) {
      var i = 2;
      while (i + 9 < img.length) {
        if (img[i] != 0xFF) break;
        final marker = img[i + 1];
        if (marker == 0xC0 || marker == 0xC2) {
          final h = (img[i + 5] << 8) | img[i + 6];
          final w = (img[i + 7] << 8) | img[i + 8];
          return (w, h);
        }
        final len = (img[i + 2] << 8) | img[i + 3];
        if (len < 2) break;
        i += 2 + len;
      }
    }
  } catch (_) {}
  return (0, 0);
}

/// FLAC PICTURE block payload (also base64'd into OGG comments).
Uint8List _flacPictureBlock(AudioFileMetadata meta) {
  final img = meta.artworkBytes!;
  final mime = ascii.encode(meta.artworkMimeType!);
  final (w, h) = imageDimensions(img);
  final out = BytesBuilder()
    ..add(_u32be(3)) // front cover
    ..add(_u32be(mime.length))
    ..add(mime)
    ..add(_u32be(0)) // description
    ..add(_u32be(w))
    ..add(_u32be(h))
    ..add(_u32be(24)) // colour depth
    ..add(_u32be(0)) // indexed colours
    ..add(_u32be(img.length))
    ..add(img);
  return out.toBytes();
}

List<String> _commentFields(
  AudioFileMetadata meta, {
  bool includePicture = true,
}) {
  final fields = <String>[
    'TITLE=${meta.title}',
    'ARTIST=${meta.artist}',
    if (meta.album != null && meta.album!.isNotEmpty) 'ALBUM=${meta.album}',
  ];
  if (includePicture && meta.hasArtwork) {
    fields.add(
      'METADATA_BLOCK_PICTURE=${base64Encode(_flacPictureBlock(meta))}',
    );
  }
  return fields;
}

const _ownedCommentKeys = {
  'TITLE',
  'ARTIST',
  'ALBUM',
  'METADATA_BLOCK_PICTURE',
};

// ---------------------------------------------------------------------------
// MP3 — ID3v2.3
// ---------------------------------------------------------------------------

Uint8List _id3v2Tag(AudioFileMetadata meta) {
  Uint8List frame(String id, Uint8List payload) {
    final out = BytesBuilder()
      ..add(ascii.encode(id))
      ..add(_u32be(payload.length))
      ..add([0, 0])
      ..add(payload);
    return out.toBytes();
  }

  Uint8List textFrame(String id, String value) {
    // Encoding 1 = UTF-16LE with BOM (ID3v2.3-compatible, Malayalam-safe).
    final units = value.codeUnits;
    final payload = BytesBuilder()
      ..addByte(1)
      ..add([0xFF, 0xFE]);
    for (final u in units) {
      payload.add([u & 0xFF, (u >> 8) & 0xFF]);
    }
    return frame(id, payload.toBytes());
  }

  final frames = BytesBuilder()
    ..add(textFrame('TIT2', meta.title))
    ..add(textFrame('TPE1', meta.artist));
  if (meta.album != null && meta.album!.isNotEmpty) {
    frames.add(textFrame('TALB', meta.album!));
  }
  if (meta.hasArtwork) {
    final payload = BytesBuilder()
      ..addByte(0) // latin-1 for mime/description
      ..add(ascii.encode(meta.artworkMimeType!))
      ..addByte(0)
      ..addByte(3) // front cover
      ..addByte(0) // empty description
      ..add(meta.artworkBytes!);
    frames.add(frame('APIC', payload.toBytes()));
  }
  final body = frames.toBytes();
  final size = body.length;
  final header = Uint8List.fromList([
    ...ascii.encode('ID3'),
    3, 0, // v2.3
    0, // flags
    (size >> 21) & 0x7F,
    (size >> 14) & 0x7F,
    (size >> 7) & 0x7F,
    size & 0x7F,
  ]);
  return Uint8List.fromList([...header, ...body]);
}

Uint8List? _tagMp3(Uint8List bytes, AudioFileMetadata meta) {
  var audioStart = 0;
  if (bytes.length >= 10 &&
      String.fromCharCodes(bytes.sublist(0, 3)) == 'ID3') {
    final size =
        ((bytes[6] & 0x7F) << 21) |
        ((bytes[7] & 0x7F) << 14) |
        ((bytes[8] & 0x7F) << 7) |
        (bytes[9] & 0x7F);
    audioStart = 10 + size + ((bytes[5] & 0x10) != 0 ? 10 : 0);
    if (audioStart > bytes.length) return null;
  }
  if (bytes.length - audioStart < 4) return null;
  final out = BytesBuilder()
    ..add(_id3v2Tag(meta))
    ..add(Uint8List.sublistView(bytes, audioStart));
  return out.toBytes();
}

// ---------------------------------------------------------------------------
// WAV — RIFF id3 chunk
// ---------------------------------------------------------------------------

Uint8List? _tagWav(Uint8List bytes, AudioFileMetadata meta) {
  if (bytes.length < 44) return null;
  // Walk chunks, dropping any existing id3 chunk.
  final kept = BytesBuilder();
  var offset = 12;
  var sawData = false;
  while (offset + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final size = _readU32le(bytes, offset + 4);
    final chunkEnd = offset + 8 + size + (size.isOdd ? 1 : 0);
    if (chunkEnd > bytes.length) return null;
    if (id == 'data') sawData = true;
    if (id.toLowerCase() != 'id3 ') {
      kept.add(Uint8List.sublistView(bytes, offset, chunkEnd));
    }
    offset = chunkEnd;
  }
  if (!sawData) return null;
  final tag = _id3v2Tag(meta);
  final body = BytesBuilder()
    ..add(ascii.encode('WAVE'))
    ..add(kept.toBytes())
    ..add(ascii.encode('id3 '))
    ..add(_u32le(tag.length))
    ..add(tag);
  if (tag.length.isOdd) body.addByte(0);
  final bodyBytes = body.toBytes();
  final out = BytesBuilder()
    ..add(ascii.encode('RIFF'))
    ..add(_u32le(bodyBytes.length))
    ..add(bodyBytes);
  return out.toBytes();
}

// ---------------------------------------------------------------------------
// FLAC — Vorbis comment + PICTURE blocks
// ---------------------------------------------------------------------------

Uint8List? _tagFlac(Uint8List bytes, AudioFileMetadata meta) {
  if (bytes.length < 8) return null;
  var offset = 4;
  final blocks = <(int, Uint8List)>[]; // (type, payload)
  var last = false;
  while (!last) {
    if (offset + 4 > bytes.length) return null;
    final header = bytes[offset];
    last = (header & 0x80) != 0;
    final type = header & 0x7F;
    final len =
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
    if (offset + 4 + len > bytes.length) return null;
    blocks.add((
      type,
      Uint8List.sublistView(bytes, offset + 4, offset + 4 + len),
    ));
    offset += 4 + len;
  }
  if (blocks.isEmpty || blocks.first.$1 != 0) return null; // STREAMINFO first
  final audio = Uint8List.sublistView(bytes, offset);

  // Preserve vendor string + foreign comment fields.
  var vendor = 'Spotune';
  final foreign = <String>[];
  for (final (type, payload) in blocks) {
    if (type != 4) continue;
    try {
      var p = 0;
      final vlen = _readU32le(payload, p);
      p += 4;
      vendor = utf8.decode(payload.sublist(p, p + vlen));
      p += vlen;
      final count = _readU32le(payload, p);
      p += 4;
      for (var i = 0; i < count; i++) {
        final flen = _readU32le(payload, p);
        p += 4;
        final field = utf8.decode(payload.sublist(p, p + flen));
        p += flen;
        final key = field.split('=').first.toUpperCase();
        if (!_ownedCommentKeys.contains(key)) foreign.add(field);
      }
    } catch (_) {
      // Unparseable existing comment: replace it wholesale.
      foreign.clear();
    }
  }

  final comment = BytesBuilder()
    ..add(_u32le(utf8.encode(vendor).length))
    ..add(utf8.encode(vendor));
  final fields = [...foreign, ..._commentFields(meta, includePicture: false)];
  comment.add(_u32le(fields.length));
  for (final f in fields) {
    final encoded = utf8.encode(f);
    comment.add(_u32le(encoded.length));
    comment.add(encoded);
  }

  final newBlocks = <(int, Uint8List)>[
    blocks.first,
    (4, comment.toBytes()),
    if (meta.hasArtwork) (6, _flacPictureBlock(meta)),
    // Keep other blocks (seektable, cuesheet, application…), drop old
    // comment/picture/padding.
    ...blocks.skip(1).where((b) => b.$1 != 4 && b.$1 != 6 && b.$1 != 1),
  ];

  final out = BytesBuilder()..add(ascii.encode('fLaC'));
  for (var i = 0; i < newBlocks.length; i++) {
    final (type, payload) = newBlocks[i];
    if (payload.length > 0xFFFFFF) return null;
    out.addByte((i == newBlocks.length - 1 ? 0x80 : 0) | type);
    out.add([
      (payload.length >> 16) & 0xFF,
      (payload.length >> 8) & 0xFF,
      payload.length & 0xFF,
    ]);
    out.add(payload);
  }
  out.add(audio);
  return out.toBytes();
}

// ---------------------------------------------------------------------------
// OGG (Opus/Vorbis) — comment packet rewrite with page re-framing
// ---------------------------------------------------------------------------

final _oggCrcTable = () {
  final table = List<int>.filled(256, 0);
  for (var i = 0; i < 256; i++) {
    var r = i << 24;
    for (var j = 0; j < 8; j++) {
      r = (r & 0x80000000) != 0 ? ((r << 1) ^ 0x04C11DB7) : (r << 1);
      r &= 0xFFFFFFFF;
    }
    table[i] = r;
  }
  return table;
}();

int _oggCrc(Uint8List data) {
  var crc = 0;
  for (final b in data) {
    crc = ((crc << 8) & 0xFFFFFFFF) ^ _oggCrcTable[((crc >> 24) ^ b) & 0xFF];
  }
  return crc;
}

class _OggPacket {
  Uint8List data;
  int? granule; // granule of the page this packet ended on, if it ended one
  _OggPacket(this.data, this.granule);
}

Uint8List? _tagOgg(Uint8List bytes, AudioFileMetadata meta) {
  // Parse pages -> packets.
  final packets = <_OggPacket>[];
  int? serial;
  var offset = 0;
  var current = BytesBuilder();
  var inPacket = false;
  while (offset < bytes.length) {
    if (offset + 27 > bytes.length) return null;
    if (String.fromCharCodes(bytes.sublist(offset, offset + 4)) != 'OggS') {
      return null;
    }
    final headerType = bytes[offset + 5];
    final granule = ByteData.sublistView(
      bytes,
      offset + 6,
      offset + 14,
    ).getInt64(0, Endian.little);
    final pageSerial = _readU32le(bytes, offset + 14);
    serial ??= pageSerial;
    if (pageSerial != serial) return null; // chained/multiplexed: leave alone
    final segCount = bytes[offset + 26];
    if (offset + 27 + segCount > bytes.length) return null;
    final segments = bytes.sublist(offset + 27, offset + 27 + segCount);
    var pos = offset + 27 + segCount;
    final continued = (headerType & 0x01) != 0;
    if (continued != inPacket) return null;
    for (var s = 0; s < segCount; s++) {
      final len = segments[s];
      if (pos + len > bytes.length) return null;
      current.add(Uint8List.sublistView(bytes, pos, pos + len));
      pos += len;
      inPacket = true;
      if (len < 255) {
        packets.add(_OggPacket(current.toBytes(), null));
        current = BytesBuilder();
        inPacket = false;
      }
    }
    // The page granule belongs to the last packet completed on this page.
    if (packets.isNotEmpty && granule != -1) {
      packets.last.granule = granule;
    }
    offset = pos;
  }
  if (inPacket || packets.length < 2) return null;

  // Identify codec + comment packet.
  final idPacket = packets[0].data;
  final isOpus =
      idPacket.length >= 8 &&
      String.fromCharCodes(idPacket.sublist(0, 8)) == 'OpusHead';
  final isVorbis =
      idPacket.length >= 7 &&
      idPacket[0] == 0x01 &&
      String.fromCharCodes(idPacket.sublist(1, 7)) == 'vorbis';
  if (!isOpus && !isVorbis) return null;

  final commentPacket = packets[1].data;
  final prefix = isOpus ? 'OpusTags'.codeUnits : [0x03, ...'vorbis'.codeUnits];
  if (commentPacket.length < prefix.length) return null;
  for (var i = 0; i < prefix.length; i++) {
    if (commentPacket[i] != prefix[i]) return null;
  }

  // Parse existing comment, preserve vendor + foreign fields.
  var vendor = 'Spotune';
  final foreign = <String>[];
  try {
    var p = prefix.length;
    final vlen = _readU32le(commentPacket, p);
    p += 4;
    vendor = utf8.decode(commentPacket.sublist(p, p + vlen));
    p += vlen;
    final count = _readU32le(commentPacket, p);
    p += 4;
    for (var i = 0; i < count; i++) {
      final flen = _readU32le(commentPacket, p);
      p += 4;
      final field = utf8.decode(commentPacket.sublist(p, p + flen));
      p += flen;
      final key = field.split('=').first.toUpperCase();
      if (!_ownedCommentKeys.contains(key)) foreign.add(field);
    }
  } catch (_) {
    foreign.clear();
  }

  final newComment = BytesBuilder()
    ..add(prefix)
    ..add(_u32le(utf8.encode(vendor).length))
    ..add(utf8.encode(vendor));
  final fields = [...foreign, ..._commentFields(meta)];
  newComment.add(_u32le(fields.length));
  for (final f in fields) {
    final encoded = utf8.encode(f);
    newComment.add(_u32le(encoded.length));
    newComment.add(encoded);
  }
  if (isVorbis) newComment.addByte(0x01); // framing bit
  packets[1] = _OggPacket(newComment.toBytes(), packets[1].granule);

  // Re-frame pages. Force a page break after any packet whose granule is
  // known so seek positions are preserved exactly.
  final out = BytesBuilder();
  var sequence = 0;
  var pageSegments = <int>[];
  var pageData = BytesBuilder();
  var pageGranule = -1;
  var pageContinued = false;
  var firstPage = true;

  void flushPage({required bool eos}) {
    if (pageSegments.isEmpty && !eos) return;
    final data = pageData.toBytes();
    final header = BytesBuilder()
      ..add(ascii.encode('OggS'))
      ..addByte(0)
      ..addByte(
        (pageContinued ? 0x01 : 0) | (firstPage ? 0x02 : 0) | (eos ? 0x04 : 0),
      );
    final granuleBytes = Uint8List(8)
      ..buffer.asByteData().setInt64(0, pageGranule, Endian.little);
    header
      ..add(granuleBytes)
      ..add(_u32le(serial!))
      ..add(_u32le(sequence++))
      ..add(_u32le(0)) // CRC placeholder
      ..addByte(pageSegments.length)
      ..add(pageSegments);
    final page = Uint8List.fromList([...header.toBytes(), ...data]);
    final crc = _oggCrc(page);
    page.buffer.asByteData().setUint32(22, crc, Endian.little);
    out.add(page);
    pageSegments = <int>[];
    pageData = BytesBuilder();
    pageGranule = -1;
    firstPage = false;
  }

  for (var i = 0; i < packets.length; i++) {
    final packet = packets[i];
    var pos = 0;
    var firstFragment = true;
    while (true) {
      // Segment table for this packet fragment.
      final remaining = packet.data.length - pos;
      final segmentsNeeded = remaining ~/ 255 + 1;
      final room = 255 - pageSegments.length;
      if (room <= 0) {
        pageGranule = -1;
        flushPage(eos: false);
        pageContinued = true;
        continue;
      }
      final takeSegments = segmentsNeeded < room ? segmentsNeeded : room;
      final isFinalFragment = takeSegments == segmentsNeeded;
      final takeBytes = isFinalFragment ? remaining : takeSegments * 255;
      if (pageSegments.isEmpty) {
        pageContinued = !firstFragment;
      }
      var left = takeBytes;
      while (left >= 255) {
        pageSegments.add(255);
        left -= 255;
      }
      if (isFinalFragment) pageSegments.add(left);
      pageData.add(Uint8List.sublistView(packet.data, pos, pos + takeBytes));
      pos += takeBytes;
      firstFragment = false;
      if (isFinalFragment) break;
      pageGranule = -1;
      flushPage(eos: false);
      pageContinued = true;
    }
    if (packet.granule != null) {
      pageGranule = packet.granule!;
      flushPage(eos: i == packets.length - 1);
      pageContinued = false;
    } else if (i == packets.length - 1) {
      flushPage(eos: true);
    }
  }
  return out.toBytes();
}

// ---------------------------------------------------------------------------
// M4A / MP4 — moov/udta/meta/ilst
// ---------------------------------------------------------------------------

class _Mp4Box {
  final String type;
  final int start; // offset of box header
  final int headerSize;
  final int size; // total size including header
  _Mp4Box(this.type, this.start, this.headerSize, this.size);
  int get payloadStart => start + headerSize;
  int get end => start + size;
}

List<_Mp4Box>? _parseMp4Boxes(Uint8List bytes, int start, int end) {
  final boxes = <_Mp4Box>[];
  var offset = start;
  while (offset < end) {
    if (offset + 8 > end) return null;
    var size = _readU32be(bytes, offset);
    final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
    var headerSize = 8;
    if (size == 1) {
      if (offset + 16 > end) return null;
      final large = ByteData.sublistView(
        bytes,
        offset + 8,
        offset + 16,
      ).getUint64(0);
      if (large > 0x7FFFFFFF) return null;
      size = large;
      headerSize = 16;
    } else if (size == 0) {
      size = end - offset; // extends to end of parent/file
    }
    if (size < headerSize || offset + size > end) return null;
    boxes.add(_Mp4Box(type, offset, headerSize, size));
    offset += size;
  }
  return offset == end ? boxes : null;
}

Uint8List _mp4Box(String type, List<int> payload) {
  final out = BytesBuilder()
    ..add(_u32be(8 + payload.length))
    ..add(type.codeUnits)
    ..add(payload);
  return out.toBytes();
}

Uint8List _ilstItem(String type, int dataType, List<int> value) {
  final data = BytesBuilder()
    ..add(_u32be(dataType)) // type flags
    ..add(_u32be(0)) // locale
    ..add(value);
  return _mp4Box(type, _mp4Box('data', data.toBytes()));
}

/// Rebuilds a container box, replacing/inserting [childType] with
/// [newChild] (or removing it when null), preserving other children.
Uint8List? _rebuildMp4Container(
  Uint8List bytes,
  _Mp4Box box,
  String childType,
  Uint8List? newChild, {
  int prefixBytes = 0,
}) {
  final children = _parseMp4Boxes(
    bytes,
    box.payloadStart + prefixBytes,
    box.end,
  );
  if (children == null) return null;
  final payload = BytesBuilder();
  if (prefixBytes > 0) {
    payload.add(
      Uint8List.sublistView(
        bytes,
        box.payloadStart,
        box.payloadStart + prefixBytes,
      ),
    );
  }
  var replaced = false;
  for (final child in children) {
    if (child.type == childType && !replaced) {
      if (newChild != null) payload.add(newChild);
      replaced = true;
    } else if (child.type == childType) {
      // Drop duplicates of the box we own.
      continue;
    } else {
      payload.add(Uint8List.sublistView(bytes, child.start, child.end));
    }
  }
  if (!replaced && newChild != null) payload.add(newChild);
  return _mp4Box(box.type, payload.toBytes());
}

Uint8List? _tagMp4(Uint8List bytes, AudioFileMetadata meta) {
  final top = _parseMp4Boxes(bytes, 0, bytes.length);
  if (top == null) return null;
  _Mp4Box? moov;
  _Mp4Box? mdat;
  for (final b in top) {
    if (b.type == 'moov') moov = b;
    if (b.type == 'mdat') mdat = b;
  }
  if (moov == null) return null;

  // Build ilst.
  final ilstPayload = BytesBuilder()
    ..add(_ilstItem('©nam', 1, utf8.encode(meta.title)))
    ..add(_ilstItem('©ART', 1, utf8.encode(meta.artist)));
  if (meta.album != null && meta.album!.isNotEmpty) {
    ilstPayload.add(_ilstItem('©alb', 1, utf8.encode(meta.album!)));
  }
  if (meta.hasArtwork) {
    final dataType = switch (meta.artworkMimeType) {
      'image/jpeg' => 13,
      'image/png' => 14,
      _ => 0,
    };
    if (dataType != 0) {
      ilstPayload.add(_ilstItem('covr', dataType, meta.artworkBytes!));
    }
  }
  final ilst = _mp4Box('ilst', ilstPayload.toBytes());

  // Find/create udta > meta > ilst, preserving siblings at each level.
  final moovChildren = _parseMp4Boxes(bytes, moov.payloadStart, moov.end);
  if (moovChildren == null) return null;
  _Mp4Box? udta;
  for (final b in moovChildren) {
    if (b.type == 'udta') udta = b;
  }

  Uint8List newUdta;
  if (udta == null) {
    final hdlr = _mp4Box('hdlr', [
      ..._u32be(0), // version/flags
      ..._u32be(0), // pre_defined
      ...'mdir'.codeUnits,
      ..._u32be(0), ..._u32be(0), ..._u32be(0), // reserved
      ...'appl'.codeUnits, 0,
    ]);
    final metaBox = _mp4Box('meta', [..._u32be(0), ...hdlr, ...ilst]);
    newUdta = _mp4Box('udta', metaBox);
  } else {
    final udtaChildren = _parseMp4Boxes(bytes, udta.payloadStart, udta.end);
    if (udtaChildren == null) return null;
    _Mp4Box? metaBox;
    for (final b in udtaChildren) {
      if (b.type == 'meta') metaBox = b;
    }
    Uint8List newMeta;
    if (metaBox == null) {
      final hdlr = _mp4Box('hdlr', [
        ..._u32be(0),
        ..._u32be(0),
        ...'mdir'.codeUnits,
        ..._u32be(0),
        ..._u32be(0),
        ..._u32be(0),
        ...'appl'.codeUnits,
        0,
      ]);
      newMeta = _mp4Box('meta', [..._u32be(0), ...hdlr, ...ilst]);
    } else {
      // meta is a FullBox: 4 bytes version/flags before children.
      final rebuilt = _rebuildMp4Container(
        bytes,
        metaBox,
        'ilst',
        ilst,
        prefixBytes: 4,
      );
      if (rebuilt == null) return null;
      newMeta = rebuilt;
    }
    final rebuiltUdta = _rebuildMp4Container(bytes, udta, 'meta', newMeta);
    if (rebuiltUdta == null) return null;
    newUdta = rebuiltUdta;
  }

  var newMoov = _rebuildMp4Container(bytes, moov, 'udta', newUdta);
  if (newMoov == null) return null;

  // If moov precedes mdat, chunk offsets shift by the moov size delta.
  final delta = newMoov.length - moov.size;
  if (delta != 0 && mdat != null && moov.start < mdat.start) {
    newMoov = _adjustChunkOffsets(newMoov, delta);
    if (newMoov.length != moov.size + delta) return null;
  }

  final out = BytesBuilder();
  for (final b in top) {
    if (b.type == 'moov') {
      out.add(newMoov);
    } else {
      out.add(Uint8List.sublistView(bytes, b.start, b.end));
    }
  }
  return out.toBytes();
}

/// Adds [delta] to every stco/co64 entry inside a rebuilt moov box.
Uint8List _adjustChunkOffsets(Uint8List moov, int delta) {
  final result = Uint8List.fromList(moov);
  void walk(int start, int end) {
    final boxes = _parseMp4Boxes(result, start, end);
    if (boxes == null) return;
    for (final box in boxes) {
      if (box.type == 'stco' || box.type == 'co64') {
        final entrySize = box.type == 'stco' ? 4 : 8;
        if (box.payloadStart + 8 > box.end) continue;
        final count = _readU32be(result, box.payloadStart + 4);
        var pos = box.payloadStart + 8;
        for (var i = 0; i < count && pos + entrySize <= box.end; i++) {
          if (entrySize == 4) {
            final value = _readU32be(result, pos) + delta;
            result.buffer.asByteData().setUint32(pos, value & 0xFFFFFFFF);
          } else {
            final view = ByteData.sublistView(result, pos, pos + 8);
            final value = view.getUint64(0) + delta;
            result.buffer.asByteData().setUint64(pos, value);
          }
          pos += entrySize;
        }
      } else if (const {
        'moov',
        'trak',
        'mdia',
        'minf',
        'stbl',
        'edts',
        'dinf',
      }.contains(box.type)) {
        walk(box.payloadStart, box.end);
      }
    }
  }

  // moov payload starts after its 8-byte header (rebuilt boxes are 32-bit).
  walk(8, result.length);
  return result;
}

// ---------------------------------------------------------------------------
// WebM — Matroska Tags + Attachments (append-only, scannable layouts)
// ---------------------------------------------------------------------------

int _ebmlIdLength(int firstByte) {
  for (var i = 0; i < 4; i++) {
    if ((firstByte & (0x80 >> i)) != 0) return i + 1;
  }
  return 0;
}

int _ebmlSizeLength(int firstByte) {
  for (var i = 0; i < 8; i++) {
    if ((firstByte & (0x80 >> i)) != 0) return i + 1;
  }
  return 0;
}

Uint8List _ebmlSize(int value) {
  for (var len = 1; len <= 8; len++) {
    final max = (1 << (7 * len)) - 2; // all-ones is reserved for "unknown"
    if (value <= max) {
      final out = Uint8List(len);
      var v = value | (1 << (7 * len));
      for (var i = len - 1; i >= 0; i--) {
        out[i] = v & 0xFF;
        v >>= 8;
      }
      return out;
    }
  }
  throw StateError('EBML size too large');
}

Uint8List _ebmlElement(List<int> id, List<int> payload) {
  final out = BytesBuilder()
    ..add(id)
    ..add(_ebmlSize(payload.length))
    ..add(payload);
  return out.toBytes();
}

Uint8List? _tagWebm(Uint8List bytes, AudioFileMetadata meta) {
  if (bytes.length < 8) return null;

  // (id, dataStart, size) with size -1 for unknown.
  (List<int>, int, int)? readElementHeader(int at) {
    if (at >= bytes.length) return null;
    final idLen = _ebmlIdLength(bytes[at]);
    if (idLen == 0 || at + idLen >= bytes.length) return null;
    final sizeLen = _ebmlSizeLength(bytes[at + idLen]);
    if (sizeLen == 0 || at + idLen + sizeLen > bytes.length) return null;
    var size = bytes[at + idLen] & (0xFF >> sizeLen);
    for (var i = 1; i < sizeLen; i++) {
      size = (size << 8) | bytes[at + idLen + i];
    }
    final unknown = size == (1 << (7 * sizeLen)) - 1;
    return (bytes.sublist(at, at + idLen), at + idLen + sizeLen,
        unknown ? -1 : size);
  }

  bool idIs(List<int> id, List<int> want) =>
      id.length == want.length &&
      List.generate(id.length, (i) => id[i] == want[i]).every((e) => e);

  final ebml = readElementHeader(0);
  if (ebml == null || ebml.$3 < 0) return null;
  final segmentOffset = ebml.$2 + ebml.$3;
  final segment = readElementHeader(segmentOffset);
  if (segment == null || !idIs(segment.$1, [0x18, 0x53, 0x80, 0x67])) {
    return null;
  }
  final segmentDataStart = segment.$2;
  final segmentSize = segment.$3;
  final segmentEnd =
      segmentSize < 0 ? bytes.length : segmentDataStart + segmentSize;
  if (segmentEnd > bytes.length) return null;

  // Scan top-level Segment children; bail on unknown-size children (e.g.
  // an open-ended Cluster) because offsets after them cannot be patched.
  final children = <(List<int>, int, int)>[]; // (id, elementStart, totalSize)
  var pos = segmentDataStart;
  while (pos < segmentEnd) {
    final child = readElementHeader(pos);
    if (child == null || child.$3 < 0) return null;
    final total = (child.$2 - pos) + child.$3;
    if (pos + total > segmentEnd) return null;
    children.add((child.$1, pos, total));
    pos += total;
  }
  if (pos != segmentEnd) return null;

  // Already tagged by us? (cover attachment + TITLE tag present)
  bool contains(List<int> needle) {
    outer:
    for (var i = 0; i + needle.length <= bytes.length; i++) {
      for (var j = 0; j < needle.length; j++) {
        if (bytes[i + j] != needle[j]) continue outer;
      }
      return true;
    }
    return false;
  }

  final hasOurCover =
      contains('cover.jpg'.codeUnits) || contains('cover.png'.codeUnits);
  if (hasOurCover && contains('TITLE'.codeUnits)) return bytes;

  // Build Tags + Attachments. They are inserted before the first Cluster
  // (right after SeekHead when present) because players only load
  // tags/attachments they encounter while scanning the segment head —
  // appended copies after Cues are ignored by ffmpeg/VLC.
  final additions = BytesBuilder();
  Uint8List simpleTag(String name, String value) => _ebmlElement(
        [0x67, 0xC8], // SimpleTag
        [
          ..._ebmlElement([0x45, 0xA3], utf8.encode(name)), // TagName
          ..._ebmlElement([0x44, 0x87], utf8.encode(value)), // TagString
        ],
      );
  final tag = _ebmlElement([0x73, 0x73], [
    // Tag
    ..._ebmlElement([0x63, 0xC0], const []), // Targets (whole file)
    ...simpleTag('TITLE', meta.title),
    ...simpleTag('ARTIST', meta.artist),
    if (meta.album != null && meta.album!.isNotEmpty)
      ...simpleTag('ALBUM', meta.album!),
  ]);
  additions.add(_ebmlElement([0x12, 0x54, 0xC3, 0x67], tag)); // Tags
  if (meta.hasArtwork && !hasOurCover) {
    final ext = meta.artworkMimeType == 'image/png' ? 'png' : 'jpg';
    final attached = _ebmlElement([0x61, 0xA7], [
      // AttachedFile
      ..._ebmlElement([0x46, 0x6E], utf8.encode('cover.$ext')), // FileName
      ..._ebmlElement(
          [0x46, 0x60], ascii.encode(meta.artworkMimeType!)), // FileMimeType
      ..._ebmlElement([0x46, 0x5C], meta.artworkBytes!), // FileData
      ..._ebmlElement([0x46, 0xAE], [0x53, 0x50, 0x4F, 0x54]), // FileUID
    ]);
    additions
        .add(_ebmlElement([0x19, 0x41, 0xA4, 0x69], attached)); // Attachments
  }
  final added = additions.toBytes();

  // Insertion point: right after SeekHead when present, else segment
  // start. Everything at/after it shifts by the added bytes (plus any
  // SeekHead growth from widened position values).
  (List<int>, int, int)? seekHead;
  (List<int>, int, int)? cues;
  for (final child in children) {
    if (idIs(child.$1, [0x11, 0x4D, 0x9B, 0x74])) seekHead = child;
    if (idIs(child.$1, [0x1C, 0x53, 0xBB, 0x6B])) cues = child;
  }
  final insertRelative =
      seekHead == null ? 0 : (seekHead.$2 + seekHead.$3) - segmentDataStart;

  // Rebuilds an element, patching uint children at/after [insertRelative]
  // by [delta] (widening their encoding when needed). Returns null on a
  // CRC element (which patching would invalidate) or bad structure.
  Uint8List? rebuildPatched(
    int start,
    int end,
    Set<String> containerIds,
    Set<String> uintIds,
    int delta,
  ) {
    final header = readElementHeader(start);
    if (header == null || header.$3 < 0) return null;
    final payload = BytesBuilder();
    var p = header.$2;
    while (p < end) {
      final el = readElementHeader(p);
      if (el == null || el.$3 < 0) return null;
      final elEnd = el.$2 + el.$3;
      if (elEnd > end) return null;
      final idHex = el.$1.map((b) => b.toRadixString(16)).join();
      if (idHex == 'bf') return null; // CRC-32
      if (uintIds.contains(idHex)) {
        var value = 0;
        for (var i = 0; i < el.$3; i++) {
          value = (value << 8) | bytes[el.$2 + i];
        }
        if (value >= insertRelative) value += delta;
        var width = el.$3;
        while (value >= (1 << (8 * width))) {
          width++;
        }
        final encoded = Uint8List(width);
        var v = value;
        for (var i = width - 1; i >= 0; i--) {
          encoded[i] = v & 0xFF;
          v >>= 8;
        }
        payload.add(_ebmlElement(el.$1, encoded));
      } else if (containerIds.contains(idHex)) {
        final rebuilt =
            rebuildPatched(p, elEnd, containerIds, uintIds, delta);
        if (rebuilt == null) return null;
        payload.add(rebuilt);
      } else {
        payload.add(Uint8List.sublistView(bytes, p, elEnd));
      }
      p = elEnd;
    }
    if (p != end) return null;
    return _ebmlElement(header.$1, payload.toBytes());
  }

  // SeekHead growth shifts everything after it, which can widen more
  // position values — iterate to a fixed point (converges in ≤3 rounds).
  var seekHeadDelta = 0;
  Uint8List? newSeekHead;
  Uint8List? newCues;
  for (var round = 0; round < 5; round++) {
    final delta = added.length + seekHeadDelta;
    if (seekHead != null) {
      newSeekHead = rebuildPatched(seekHead.$2, seekHead.$2 + seekHead.$3,
          {'4dbb'}, {'53ac'}, delta);
      if (newSeekHead == null) return null;
      final newDelta = newSeekHead.length - seekHead.$3;
      if (newDelta != seekHeadDelta) {
        seekHeadDelta = newDelta;
        continue;
      }
    }
    if (cues != null) {
      newCues = rebuildPatched(
          cues.$2, cues.$2 + cues.$3, {'bb', 'b7'}, {'f1'}, delta);
      if (newCues == null) return null;
    }
    break;
  }

  final segmentPayload = BytesBuilder();
  var inserted = false;
  if (seekHead == null) {
    segmentPayload.add(added);
    inserted = true;
  }
  for (final (_, start, total) in children) {
    if (seekHead != null && start == seekHead.$2) {
      segmentPayload.add(newSeekHead!);
      segmentPayload.add(added);
      inserted = true;
    } else if (cues != null && start == cues.$2) {
      segmentPayload.add(newCues!);
    } else {
      segmentPayload.add(Uint8List.sublistView(bytes, start, start + total));
    }
  }
  if (!inserted) return null;
  final payloadBytes = segmentPayload.toBytes();

  final out = BytesBuilder()
    ..add(Uint8List.sublistView(bytes, 0, segmentOffset + 4))
    ..add(segmentSize < 0
        ? [0xFF] // keep unknown-size segment
        : _ebmlSize(payloadBytes.length))
    ..add(payloadBytes)
    ..add(Uint8List.sublistView(bytes, segmentEnd));
  return out.toBytes();
}

/// Isolate entry point for [tagAudioBytes] (used via `compute` so tagging
/// a large lossless download never blocks the UI).
Uint8List? tagAudioBytesIsolate(
  (Uint8List, AudioFileMetadata, String?, String?) args,
) => tagAudioBytes(args.$1, args.$2, extension: args.$3, mimeType: args.$4);
