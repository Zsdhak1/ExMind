import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 默认压缩包体积上限（30 MB）。
const int defaultMaxZipCompressedBytes = 30 * 1024 * 1024;

/// 默认压缩包条目数量上限。
const int defaultMaxZipEntries = 2048;

/// 默认单个解压条目体积上限（16 MB）。
const int defaultMaxZipEntryBytes = 16 * 1024 * 1024;

/// 默认单个压缩包累计解压字节上限（48 MB）。
const int defaultMaxZipTotalBytes = 48 * 1024 * 1024;

/// 跟踪单个压缩包跨多次读取时的累计解压字节预算，防止多条目组合解压炸弹。
class ZipBudgetTracker {
  ZipBudgetTracker({this.maxTotalBytes = defaultMaxZipTotalBytes});

  final int maxTotalBytes;
  int _usedBytes = 0;

  int get usedBytes => _usedBytes;

  int get remainingBytes =>
      maxTotalBytes > _usedBytes ? maxTotalBytes - _usedBytes : 0;

  void consume(int bytes) {
    if (bytes < 0 || _usedBytes + bytes > maxTotalBytes) {
      throw FormatException(
        '压缩包累计解压体积超过上限（${maxTotalBytes ~/ (1024 * 1024)} MB）',
      );
    }
    _usedBytes += bytes;
  }
}

/// 在严格限制输入体积与条目数的前提下解码 ZIP 归档元数据。
Archive decodeZipArchiveBounded(
  Uint8List bytes, {
  int maxCompressedBytes = defaultMaxZipCompressedBytes,
  int maxEntries = defaultMaxZipEntries,
}) {
  if (bytes.length > maxCompressedBytes) {
    throw FormatException(
      '压缩包体积超过上限（${maxCompressedBytes ~/ (1024 * 1024)} MB）',
    );
  }
  var seenEntries = 0;
  final archive = ZipDecoder().decodeBytes(
    bytes,
    callback: (_) {
      seenEntries++;
      if (seenEntries > maxEntries) {
        throw FormatException('压缩包条目数超过上限（$maxEntries）');
      }
    },
  );
  if (archive.files.length > maxEntries) {
    throw FormatException('压缩包条目数超过上限（$maxEntries）');
  }
  return archive;
}

/// 有界读取单个 ZIP 文件条目的解压字节，拒绝伪造头部或实际解压超限的数据。
Uint8List readZipEntryBytesBounded(
  ArchiveFile entry, {
  int maxBytes = defaultMaxZipEntryBytes,
  ZipBudgetTracker? budget,
}) {
  if (!entry.isFile) {
    throw FormatException('ZIP 条目不是普通文件：${entry.name}');
  }
  final effectiveMax = budget == null
      ? maxBytes
      : (maxBytes < budget.remainingBytes ? maxBytes : budget.remainingBytes);
  if (effectiveMax < 0) {
    throw const FormatException('压缩包累计解压体积超过上限');
  }
  if (entry.size > effectiveMax) {
    throw FormatException(
      'ZIP 条目「${entry.name}」声明体积超过上限（${effectiveMax ~/ (1024 * 1024)} MB）',
    );
  }

  final out = _BoundedOutputStream(maxBytes: effectiveMax, budget: budget);
  try {
    entry.writeContent(out, freeMemory: true);
  } on ArchiveLimitException {
    throw FormatException('ZIP 条目「${entry.name}」解压体积超过上限');
  }
  if (out.exceeded) {
    throw FormatException('ZIP 条目「${entry.name}」解压体积超过上限');
  }
  return out.getBytes();
}

class _BoundedOutputStream extends OutputStream {
  _BoundedOutputStream({
    required this.maxBytes,
    this.budget,
  }) : _inner = OutputMemoryStream(
          size: maxBytes < OutputMemoryStream.defaultBufferSize ? maxBytes : null,
        ),
       super(byteOrder: ByteOrder.littleEndian);

  final int maxBytes;
  final ZipBudgetTracker? budget;
  final OutputMemoryStream _inner;
  int _written = 0;
  bool exceeded = false;

  void _add(int count) {
    if (count < 0 || _written + count > maxBytes) {
      exceeded = true;
      throw ArchiveLimitException(
        'The decoded data is larger than the $maxBytes bytes allowed',
      );
    }
    if (budget != null) {
      try {
        budget!.consume(count);
      } on FormatException {
        exceeded = true;
        throw ArchiveLimitException(
          'The decoded archive exceeds ${budget!.maxTotalBytes} bytes allowed',
        );
      }
    }
    _written += count;
  }

  @override
  int get length => _inner.length;

  @override
  void clear() {
    _inner.clear();
    _written = 0;
  }

  @override
  void flush() => _inner.flush();

  @override
  void reserve(int total) {
    // 忽略超出上限的预分配请求，防止伪造头部触发 OOM。
    if (total > 0 && total <= maxBytes) {
      _inner.reserve(total);
    }
  }

  @override
  void writeByte(int value) {
    _add(1);
    _inner.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final n = length ?? bytes.length;
    _add(n);
    _inner.writeBytes(bytes, length: n);
  }

  @override
  void writeStream(InputStream stream) {
    _add(stream.length);
    _inner.writeStream(stream);
  }

  @override
  void writeBackReference(int distance, int count) {
    _add(count);
    _inner.writeBackReference(distance, count);
  }

  @override
  Uint8List subset(int start, [int? end]) => _inner.subset(start, end);

  @override
  Uint8List getBytes() => _inner.getBytes();
}
