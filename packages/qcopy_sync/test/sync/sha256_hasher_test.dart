// ignore_for_file: lines_longer_than_80_chars

import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

/// T-03 (T-F05): SHA-256 streaming hash + content addressing.
///
/// Covers:
/// - AC-T03-3: storage_key = hex(sha256(raw bytes)) asserted against known
///   SHA-256 test vectors (protocol contract §4.3.1).
/// - AC-T03-2: streaming hash and full-bytes hash produce identical output
///   for the same input.
/// - Output format / boundary conditions (empty input, multi-chunk streams).
void main() {
  const hasher = Sha256Hasher();

  group('Sha256Hasher.hashBytes — known vectors (AC-T03-3)', () {
    // storage_key = hex(sha256(raw body)) per protocol contract §4.3.1.
    // Reference vectors: NIST FIPS 180-4 / RFC 6234 SHA-256 examples.
    test('hashBytes("abc") equals known sha256 vector', () async {
      final hex = await hasher.hashBytes(utf8.encode('abc'));
      expect(
        hex,
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('hashBytes("") equals sha256 of empty input', () async {
      final hex = await hasher.hashBytes(<int>[]);
      expect(
        hex,
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });

    test('hashBytes("hello") equals known sha256 vector', () async {
      final hex = await hasher.hashBytes(utf8.encode('hello'));
      expect(
        hex,
        '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824',
      );
    });
  });

  group('Sha256Hasher output format', () {
    test('returns 64-char lowercase hex (storage_key §4.3.1)', () async {
      final hex = await hasher.hashBytes(utf8.encode('any payload'));
      expect(hex.length, 64);
      expect(
        RegExp(r'^[0-9a-f]{64}$').hasMatch(hex),
        isTrue,
        reason: 'storage_key must be lowercase hex(sha256)',
      );
    });
  });

  group('hashStream vs hashBytes consistency (AC-T03-2)', () {
    test('same input via stream and bytes yields equal digest', () async {
      final data = utf8.encode('streaming-consistency-payload');
      final fromBytes = await hasher.hashBytes(data);
      final fromStream =
          await hasher.hashStream(Stream<List<int>>.value(data));
      expect(fromStream, fromBytes);
    });

    test('multi-chunk stream equals bytes hash', () async {
      final data = utf8.encode('the quick brown fox jumps over the lazy dog');
      final fromBytes = await hasher.hashBytes(data);
      // Stream.fromIterable emits on listen and auto-completes; a manual
      // StreamController closed before a listener subscribes would never
      // resolve its close future, so we avoid that anti-pattern here.
      final fromStream = await hasher.hashStream(
        Stream<List<int>>.fromIterable([
          data.sublist(0, 10),
          data.sublist(10, 30),
          data.sublist(30),
        ]),
      );
      expect(fromStream, fromBytes);
    });

    test('multi-chunk stream equals known vector', () async {
      // "abc" split as 'a','b','c' — streaming must still equal sha256("abc").
      final fromStream = await hasher.hashStream(
        Stream<List<int>>.fromIterable([
          [0x61],
          [0x62],
          [0x63],
        ]),
      );
      expect(
        fromStream,
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('empty stream equals sha256 of empty input (boundary)', () async {
      final fromStream =
          await hasher.hashStream(const Stream<List<int>>.empty());
      expect(
        fromStream,
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });

    test('single-byte stream equals bytes hash (boundary)', () async {
      final fromBytes = await hasher.hashBytes([0x00]);
      final fromStream =
          await hasher.hashStream(Stream<List<int>>.value([0x00]));
      expect(fromStream, fromBytes);
    });
  });
}
