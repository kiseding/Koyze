import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

/// QRC（逐字歌词）密文的解码器。
///
/// 少数平台把逐字歌词以「十六进制密文」下发：密文按 8 字节一块做一次历史
/// 版本的 3DES，解出来的字节是 zlib 容器，解压后是一层 `QrcInfos` XML，
/// 真正的歌词藏在 `LyricContent` 属性里。
///
/// 这套 3DES 与公开标准有三处差异（32 位字内字节序、PC2 右半偏移、两个
/// S-box 取值），用标准库解出来是乱码，所以这里保留它自己的查表实现。
/// 它是纯计算，没有网络与平台分支，Web 端同样可用。
///
/// 配置里用 `decode: qrc` 声明，运行时由 [applyQrcTextDecode] 统一调用。
/// 非密文（普通 LRC、已经解开的文本）原样返回，因此同一条接口里主歌词
/// 加密、翻译是 Base64 时，也可以只给主歌词声明 qrc。

/// 单次解码允许的最大密文字符数（十六进制串长度）。正常歌词远小于此值。
const int maximumQrcHexLength = 2 * 1024 * 1024;

/// 解压后的最大字节数，防止异常响应把内存撑爆。
const int maximumQrcDecodedBytes = 8 * 1024 * 1024;

const String _qrcKey = '!@#)(*\$%123ZXC!@!@#)(NHL';

/// 把一段可能是 QRC 密文的文本解成明文歌词。
///
/// 不是密文、或解密/解压失败时返回 null——调用方据此保留原文。
String? decodeQrcText(String text) {
  final trimmed = text.trim();
  if (!_looksLikeHex(trimmed)) return null;
  final bytes = _hexToBytes(trimmed);
  if (bytes == null) return null;
  try {
    _decryptQrcInPlace(bytes);
    final inflated = const ZLibDecoder().decodeBytes(
      bytes,
      maxOutputSize: maximumQrcDecodedBytes,
    );
    if (inflated.isEmpty) return null;
    var plain = utf8.decode(inflated, allowMalformed: true);
    // 有的响应带 UTF-8 BOM。
    if (plain.startsWith('\uFEFF')) plain = plain.substring(1);
    return _unwrapQrcXml(plain);
  } catch (error) {
    debugPrint('[QrcDecoder] 解密失败: $error');
    return null;
  }
}

/// 配置里 `decode: qrc` 的入口：能解就解，解不开就把原文还回去。
///
/// 这样同一条接口的其它字段（例如 Base64 的翻译）不会被误当成密文。
String applyQrcTextDecode(String text) => decodeQrcText(text) ?? text;

bool _looksLikeHex(String text) {
  if (text.length < 64 || text.length > maximumQrcHexLength) return false;
  if (text.length.isOdd) return false;
  for (var i = 0; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    final isDigit = code >= 0x30 && code <= 0x39;
    final isUpper = code >= 0x41 && code <= 0x46;
    final isLower = code >= 0x61 && code <= 0x66;
    if (!isDigit && !isUpper && !isLower) return false;
  }
  return true;
}

Uint8List? _hexToBytes(String hex) {
  if (hex.length.isOdd) return null;
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    final value = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    if (value == null) return null;
    out[i] = value;
  }
  return out;
}

/// 解出来的可能还是 `QrcInfos` XML，把 `LyricContent` 属性取出来。
String _unwrapQrcXml(String text) {
  const marker = 'LyricContent="';
  final start = text.indexOf(marker);
  if (start < 0) return text;
  final contentStart = start + marker.length;
  final end = text.indexOf('"', contentStart);
  final raw = end < 0
      ? text.substring(contentStart)
      : text.substring(contentStart, end);
  return _unescapeXml(raw);
}

String _unescapeXml(String text) {
  if (!text.contains('&')) return text;
  return text
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');
}

// ---------------------------------------------------------------------------
// 下面是这套 3DES 变体本身。全部是 32 位位运算：Web 上 int 会落到 int32，
// 因此右移一律用 `>>>`（无符号），位符号位不影响结果。
// ---------------------------------------------------------------------------

void _decryptQrcInPlace(Uint8List data) {
  final key = _asciiBytes(_qrcKey);
  final schedule = _tripleKeySchedule(key, decrypt: true);
  for (var offset = 0; offset + 8 <= data.length; offset += 8) {
    var block = _desCrypt(_slice(data, offset, 8), schedule[0]);
    block = _desCrypt(block, schedule[1]);
    block = _desCrypt(block, schedule[2]);
    data.setRange(offset, offset + 8, block);
  }
}

Uint8List _slice(Uint8List data, int start, int length) =>
    Uint8List.fromList(data.sublist(start, start + length));

Uint8List _asciiBytes(String text) =>
    Uint8List.fromList([for (final code in text.codeUnits) code & 0xFF]);

int _bitnum(Uint8List a, int b, int c) =>
    ((a[b ~/ 32 * 4 + 3 - (b % 32) ~/ 8] >>> (7 - (b % 8))) & 1) << c;

int _bitnumIntr(int a, int b, int c) => ((a >>> (31 - b)) & 1) << c;

/// 从**左**边数第 b 位，放到从**右**边数第 c 位。
int _bitnumIntl(int a, int b, int c) => ((a >>> (31 - b)) & 1) << (31 - c);

int _sboxBit(int a) => (a & 0x20) | ((a & 0x1f) >>> 1) | ((a & 0x01) << 4);

const List<int> _sbox1 = [
  14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7, //
  0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8,
  4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0,
  15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13,
];

const List<int> _sbox2 = [
  15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10, //
  3, 13, 4, 7, 15, 2, 8, 15, 12, 0, 1, 10, 6, 9, 11, 5,
  0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15,
  13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9,
];

const List<int> _sbox3 = [
  10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8, //
  13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1,
  13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7,
  1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12,
];

const List<int> _sbox4 = [
  7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15, //
  13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9,
  10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4,
  3, 15, 0, 6, 10, 10, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14,
];

const List<int> _sbox5 = [
  2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9, //
  14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6,
  4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14,
  11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3,
];

const List<int> _sbox6 = [
  12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11, //
  10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8,
  9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6,
  4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13,
];

const List<int> _sbox7 = [
  4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1, //
  13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6,
  1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2,
  6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12,
];

const List<int> _sbox8 = [
  13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7, //
  1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2,
  7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8,
  2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11,
];

const List<int> _keyShifts = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1];

const List<int> _permC = [
  56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17, //
  9, 1, 58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35,
];

const List<int> _permD = [
  62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21, //
  13, 5, 60, 52, 44, 36, 28, 20, 12, 4, 27, 19, 11, 3,
];

const List<int> _compression = [
  13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9, //
  22, 18, 11, 3, 25, 7, 15, 6, 26, 19, 12, 1,
  40, 51, 30, 36, 46, 54, 29, 39, 50, 44, 32, 47,
  43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31,
];

List<int> _ip(Uint8List input) {
  final left =
      _bitnum(input, 57, 31) |
      _bitnum(input, 49, 30) |
      _bitnum(input, 41, 29) |
      _bitnum(input, 33, 28) |
      _bitnum(input, 25, 27) |
      _bitnum(input, 17, 26) |
      _bitnum(input, 9, 25) |
      _bitnum(input, 1, 24) |
      _bitnum(input, 59, 23) |
      _bitnum(input, 51, 22) |
      _bitnum(input, 43, 21) |
      _bitnum(input, 35, 20) |
      _bitnum(input, 27, 19) |
      _bitnum(input, 19, 18) |
      _bitnum(input, 11, 17) |
      _bitnum(input, 3, 16) |
      _bitnum(input, 61, 15) |
      _bitnum(input, 53, 14) |
      _bitnum(input, 45, 13) |
      _bitnum(input, 37, 12) |
      _bitnum(input, 29, 11) |
      _bitnum(input, 21, 10) |
      _bitnum(input, 13, 9) |
      _bitnum(input, 5, 8) |
      _bitnum(input, 63, 7) |
      _bitnum(input, 55, 6) |
      _bitnum(input, 47, 5) |
      _bitnum(input, 39, 4) |
      _bitnum(input, 31, 3) |
      _bitnum(input, 23, 2) |
      _bitnum(input, 15, 1) |
      _bitnum(input, 7, 0);

  final right =
      _bitnum(input, 56, 31) |
      _bitnum(input, 48, 30) |
      _bitnum(input, 40, 29) |
      _bitnum(input, 32, 28) |
      _bitnum(input, 24, 27) |
      _bitnum(input, 16, 26) |
      _bitnum(input, 8, 25) |
      _bitnum(input, 0, 24) |
      _bitnum(input, 58, 23) |
      _bitnum(input, 50, 22) |
      _bitnum(input, 42, 21) |
      _bitnum(input, 34, 20) |
      _bitnum(input, 26, 19) |
      _bitnum(input, 18, 18) |
      _bitnum(input, 10, 17) |
      _bitnum(input, 2, 16) |
      _bitnum(input, 60, 15) |
      _bitnum(input, 52, 14) |
      _bitnum(input, 44, 13) |
      _bitnum(input, 36, 12) |
      _bitnum(input, 28, 11) |
      _bitnum(input, 20, 10) |
      _bitnum(input, 12, 9) |
      _bitnum(input, 4, 8) |
      _bitnum(input, 62, 7) |
      _bitnum(input, 54, 6) |
      _bitnum(input, 46, 5) |
      _bitnum(input, 38, 4) |
      _bitnum(input, 30, 3) |
      _bitnum(input, 22, 2) |
      _bitnum(input, 14, 1) |
      _bitnum(input, 6, 0);

  return [left, right];
}

Uint8List _invIp(int left, int right) {
  final out = Uint8List(8);
  out[3] =
      _bitnumIntr(right, 7, 7) |
      _bitnumIntr(left, 7, 6) |
      _bitnumIntr(right, 15, 5) |
      _bitnumIntr(left, 15, 4) |
      _bitnumIntr(right, 23, 3) |
      _bitnumIntr(left, 23, 2) |
      _bitnumIntr(right, 31, 1) |
      _bitnumIntr(left, 31, 0);
  out[2] =
      _bitnumIntr(right, 6, 7) |
      _bitnumIntr(left, 6, 6) |
      _bitnumIntr(right, 14, 5) |
      _bitnumIntr(left, 14, 4) |
      _bitnumIntr(right, 22, 3) |
      _bitnumIntr(left, 22, 2) |
      _bitnumIntr(right, 30, 1) |
      _bitnumIntr(left, 30, 0);
  out[1] =
      _bitnumIntr(right, 5, 7) |
      _bitnumIntr(left, 5, 6) |
      _bitnumIntr(right, 13, 5) |
      _bitnumIntr(left, 13, 4) |
      _bitnumIntr(right, 21, 3) |
      _bitnumIntr(left, 21, 2) |
      _bitnumIntr(right, 29, 1) |
      _bitnumIntr(left, 29, 0);
  out[0] =
      _bitnumIntr(right, 4, 7) |
      _bitnumIntr(left, 4, 6) |
      _bitnumIntr(right, 12, 5) |
      _bitnumIntr(left, 12, 4) |
      _bitnumIntr(right, 20, 3) |
      _bitnumIntr(left, 20, 2) |
      _bitnumIntr(right, 28, 1) |
      _bitnumIntr(left, 28, 0);
  out[7] =
      _bitnumIntr(right, 3, 7) |
      _bitnumIntr(left, 3, 6) |
      _bitnumIntr(right, 11, 5) |
      _bitnumIntr(left, 11, 4) |
      _bitnumIntr(right, 19, 3) |
      _bitnumIntr(left, 19, 2) |
      _bitnumIntr(right, 27, 1) |
      _bitnumIntr(left, 27, 0);
  out[6] =
      _bitnumIntr(right, 2, 7) |
      _bitnumIntr(left, 2, 6) |
      _bitnumIntr(right, 10, 5) |
      _bitnumIntr(left, 10, 4) |
      _bitnumIntr(right, 18, 3) |
      _bitnumIntr(left, 18, 2) |
      _bitnumIntr(right, 26, 1) |
      _bitnumIntr(left, 26, 0);
  out[5] =
      _bitnumIntr(right, 1, 7) |
      _bitnumIntr(left, 1, 6) |
      _bitnumIntr(right, 9, 5) |
      _bitnumIntr(left, 9, 4) |
      _bitnumIntr(right, 17, 3) |
      _bitnumIntr(left, 17, 2) |
      _bitnumIntr(right, 25, 1) |
      _bitnumIntr(left, 25, 0);
  out[4] =
      _bitnumIntr(right, 0, 7) |
      _bitnumIntr(left, 0, 6) |
      _bitnumIntr(right, 8, 5) |
      _bitnumIntr(left, 8, 4) |
      _bitnumIntr(right, 16, 3) |
      _bitnumIntr(left, 16, 2) |
      _bitnumIntr(right, 24, 1) |
      _bitnumIntr(left, 24, 0);
  return out;
}

int _f(int state, List<int> key) {
  final t1 =
      _bitnumIntl(state, 31, 0) |
      ((state & 0xf0000000) >>> 1) |
      _bitnumIntl(state, 4, 5) |
      _bitnumIntl(state, 3, 6) |
      ((state & 0x0f000000) >>> 3) |
      _bitnumIntl(state, 8, 11) |
      _bitnumIntl(state, 7, 12) |
      ((state & 0x00f00000) >>> 5) |
      _bitnumIntl(state, 12, 17) |
      _bitnumIntl(state, 11, 18) |
      ((state & 0x000f0000) >>> 7) |
      _bitnumIntl(state, 16, 23);

  final t2 =
      _bitnumIntl(state, 15, 0) |
      ((state & 0x0000f000) << 15) |
      _bitnumIntl(state, 20, 5) |
      _bitnumIntl(state, 19, 6) |
      ((state & 0x00000f00) << 13) |
      _bitnumIntl(state, 24, 11) |
      _bitnumIntl(state, 23, 12) |
      ((state & 0x000000f0) << 11) |
      _bitnumIntl(state, 28, 17) |
      _bitnumIntl(state, 27, 18) |
      ((state & 0x0000000f) << 9) |
      _bitnumIntl(state, 0, 23);

  final bytes = <int>[
    (t1 >>> 24) & 0xff,
    (t1 >>> 16) & 0xff,
    (t1 >>> 8) & 0xff,
    (t2 >>> 24) & 0xff,
    (t2 >>> 16) & 0xff,
    (t2 >>> 8) & 0xff,
  ];
  for (var i = 0; i < 6; i++) {
    bytes[i] ^= key[i];
  }

  var out =
      (_sbox1[_sboxBit(bytes[0] >>> 2)] << 28) |
      (_sbox2[_sboxBit(((bytes[0] & 0x03) << 4) | (bytes[1] >>> 4))] << 24) |
      (_sbox3[_sboxBit(((bytes[1] & 0x0f) << 2) | (bytes[2] >>> 6))] << 20) |
      (_sbox4[_sboxBit(bytes[2] & 0x3f)] << 16) |
      (_sbox5[_sboxBit(bytes[3] >>> 2)] << 12) |
      (_sbox6[_sboxBit(((bytes[3] & 0x03) << 4) | (bytes[4] >>> 4))] << 8) |
      (_sbox7[_sboxBit(((bytes[4] & 0x0f) << 2) | (bytes[5] >>> 6))] << 4) |
      _sbox8[_sboxBit(bytes[5] & 0x3f)];

  out =
      _bitnumIntl(out, 15, 0) |
      _bitnumIntl(out, 6, 1) |
      _bitnumIntl(out, 19, 2) |
      _bitnumIntl(out, 20, 3) |
      _bitnumIntl(out, 28, 4) |
      _bitnumIntl(out, 11, 5) |
      _bitnumIntl(out, 27, 6) |
      _bitnumIntl(out, 16, 7) |
      _bitnumIntl(out, 0, 8) |
      _bitnumIntl(out, 14, 9) |
      _bitnumIntl(out, 22, 10) |
      _bitnumIntl(out, 25, 11) |
      _bitnumIntl(out, 4, 12) |
      _bitnumIntl(out, 17, 13) |
      _bitnumIntl(out, 30, 14) |
      _bitnumIntl(out, 9, 15) |
      _bitnumIntl(out, 1, 16) |
      _bitnumIntl(out, 7, 17) |
      _bitnumIntl(out, 23, 18) |
      _bitnumIntl(out, 13, 19) |
      _bitnumIntl(out, 31, 20) |
      _bitnumIntl(out, 26, 21) |
      _bitnumIntl(out, 2, 22) |
      _bitnumIntl(out, 8, 23) |
      _bitnumIntl(out, 18, 24) |
      _bitnumIntl(out, 12, 25) |
      _bitnumIntl(out, 29, 26) |
      _bitnumIntl(out, 5, 27) |
      _bitnumIntl(out, 21, 28) |
      _bitnumIntl(out, 10, 29) |
      _bitnumIntl(out, 3, 30) |
      _bitnumIntl(out, 24, 31);
  return out;
}

List<List<int>> _keySchedule(Uint8List key, {required bool decrypt}) {
  var c = 0;
  var d = 0;
  for (var i = 0; i < 28; i++) {
    c |= _bitnum(key, _permC[i], 31 - i);
    d |= _bitnum(key, _permD[i], 31 - i);
  }
  final schedule = List<List<int>>.generate(16, (_) => List<int>.filled(6, 0));
  for (var i = 0; i < 16; i++) {
    final shift = _keyShifts[i];
    c = ((c << shift) | (c >>> (28 - shift))) & 0xfffffff0;
    d = ((d << shift) | (d >>> (28 - shift))) & 0xfffffff0;
    final target = decrypt ? 15 - i : i;
    final row = schedule[target];
    for (var j = 0; j < 24; j++) {
      row[j ~/ 8] |= _bitnumIntr(c, _compression[j], 7 - (j % 8));
    }
    for (var j = 24; j < 48; j++) {
      row[j ~/ 8] |= _bitnumIntr(d, _compression[j] - 27, 7 - (j % 8));
    }
  }
  return schedule;
}

List<List<List<int>>> _tripleKeySchedule(
  Uint8List key, {
  required bool decrypt,
}) {
  // 密钥 24 字节切成三份：解密时第一份给最后一块用。
  final first = _slice(key, 0, 8);
  final second = _slice(key, 8, 8);
  final third = _slice(key, 16, 8);
  if (decrypt) {
    return [
      _keySchedule(third, decrypt: true),
      _keySchedule(second, decrypt: false),
      _keySchedule(first, decrypt: true),
    ];
  }
  return [
    _keySchedule(first, decrypt: false),
    _keySchedule(second, decrypt: true),
    _keySchedule(third, decrypt: false),
  ];
}

Uint8List _desCrypt(Uint8List input, List<List<int>> schedule) {
  final state = _ip(input);
  var left = state[0];
  var right = state[1];
  for (var i = 0; i < 15; i++) {
    final previous = right;
    right = _f(right, schedule[i]) ^ left;
    left = previous;
  }
  // 最后一轮不交换左右，和原实现一致。
  left = _f(right, schedule[15]) ^ left;
  return _invIp(left, right);
}

/// 仅供测试：把一段明文按这套 3DES 加密回去，用来验证往返一致。
@visibleForTesting
String encryptQrcForTesting(List<int> plainBytes) {
  final key = _asciiBytes(_qrcKey);
  final schedule = _tripleKeySchedule(key, decrypt: false);
  final out = Uint8List((plainBytes.length + 7) ~/ 8 * 8);
  out.setRange(0, plainBytes.length, plainBytes);
  for (var offset = 0; offset < out.length; offset += 8) {
    var block = _desCrypt(_slice(out, offset, 8), schedule[0]);
    block = _desCrypt(block, schedule[1]);
    block = _desCrypt(block, schedule[2]);
    out.setRange(offset, offset + 8, block);
  }
  final buffer = StringBuffer();
  for (final byte in out) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0').toUpperCase());
  }
  return buffer.toString();
}
