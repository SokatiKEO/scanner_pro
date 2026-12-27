import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

const int kDefaultWsPort = 45890;
const int kDefaultDiscoveryPort = 45891;
const String kDiscoveryMagic = 'SCANNER_PRO_DISCOVERY_V1';

class PairingCredentials {
  const PairingCredentials({
    required this.host,
    required this.port,
    required this.sharedSecret,
    required this.pin,
    required this.deviceName,
    this.protocolVersion = 1,
  });

  final String host;
  final int port;
  final String sharedSecret;
  final String pin;
  final String deviceName;
  final int protocolVersion;

  Uri toPairingUri() {
    return Uri(
      scheme: 'scannerpro',
      host: 'pair',
      queryParameters: {
        'host': host,
        'port': port.toString(),
        'key': sharedSecret,
        'pin': pin,
        'name': deviceName,
        'v': protocolVersion.toString(),
      },
    );
  }

  String toQrPayload() => toPairingUri().toString();

  static PairingCredentials? tryParseQrPayload(String payload) {
    final uri = Uri.tryParse(payload.trim());
    if (uri == null || uri.scheme != 'scannerpro' || uri.host != 'pair') {
      return null;
    }
    final host = uri.queryParameters['host'];
    final port = int.tryParse(uri.queryParameters['port'] ?? '');
    final key = uri.queryParameters['key'];
    final pin = uri.queryParameters['pin'];
    final name = uri.queryParameters['name'] ?? 'Desktop Companion';
    final version = int.tryParse(uri.queryParameters['v'] ?? '1') ?? 1;
    if (host == null ||
        host.isEmpty ||
        port == null ||
        key == null ||
        key.isEmpty ||
        pin == null ||
        pin.isEmpty) {
      return null;
    }
    return PairingCredentials(
      host: host,
      port: port,
      sharedSecret: key,
      pin: pin,
      deviceName: name,
      protocolVersion: version,
    );
  }

  static String generateSecretKey() {
    final random = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    return base64UrlEncode(bytes);
  }

  static String generatePin() {
    final random = Random.secure();
    final number = 100000 + random.nextInt(900000);
    return number.toString();
  }

  /// Derives a deterministic 256-bit key from a host + 6-digit PIN for manual pairing
  /// when camera QR scanning is unavailable.
  static String deriveKeyFromPin(String pin) {
    final digest = sha256.convert(utf8.encode('scannerpro-pin-v1:$pin'));
    return base64UrlEncode(digest.bytes);
  }

  Map<String, dynamic> toJson() => {
    'host': host,
    'port': port,
    'sharedSecret': sharedSecret,
    'pin': pin,
    'deviceName': deviceName,
    'protocolVersion': protocolVersion,
  };

  factory PairingCredentials.fromJson(Map<String, dynamic> json) {
    return PairingCredentials(
      host: (json['host'] ?? '').toString(),
      port: (json['port'] as num?)?.toInt() ?? kDefaultWsPort,
      sharedSecret: (json['sharedSecret'] ?? '').toString(),
      pin: (json['pin'] ?? '').toString(),
      deviceName: (json['deviceName'] ?? 'Desktop Companion').toString(),
      protocolVersion: (json['protocolVersion'] as num?)?.toInt() ?? 1,
    );
  }
}

/// Authenticated LAN encryption (SHA-256 CTR stream cipher + HMAC-SHA256 MAC)
/// so barcode payloads remain encrypted on local Wi-Fi without cloud relays.
class LocalLanCipher {
  LocalLanCipher(String base64UrlSecret)
    : _encKey = _deriveSubKey(base64UrlSecret, 'enc'),
      _macKey = _deriveSubKey(base64UrlSecret, 'mac');

  final Uint8List _encKey;
  final Uint8List _macKey;

  static Uint8List _deriveSubKey(String secret, String domain) {
    final bytes = sha256.convert(utf8.encode('$secret::$domain')).bytes;
    return Uint8List.fromList(bytes);
  }

  String encryptJson(Map<String, dynamic> payload) {
    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final random = Random.secure();
    final nonce = Uint8List.fromList(
      List<int>.generate(16, (_) => random.nextInt(256)),
    );
    final ciphertext = _xorKeystream(plaintext, nonce);
    final mac = _computeMac(nonce, ciphertext);

    return jsonEncode({
      'v': 1,
      'n': base64UrlEncode(nonce),
      'c': base64UrlEncode(ciphertext),
      'm': base64UrlEncode(mac),
    });
  }

  Map<String, dynamic>? decryptJson(String envelope) {
    try {
      final decoded = jsonDecode(envelope);
      if (decoded is! Map<String, dynamic> || decoded['v'] != 1) return null;
      final nonce = base64Url.decode(decoded['n'].toString());
      final ciphertext = base64Url.decode(decoded['c'].toString());
      final mac = base64Url.decode(decoded['m'].toString());

      final expectedMac = _computeMac(nonce, ciphertext);
      if (!_constantTimeEquals(mac, expectedMac)) {
        return null;
      }

      final plaintext = _xorKeystream(
        Uint8List.fromList(ciphertext),
        Uint8List.fromList(nonce),
      );
      final parsed = jsonDecode(utf8.decode(plaintext));
      return parsed is Map<String, dynamic> ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  Uint8List _xorKeystream(Uint8List input, Uint8List nonce) {
    final output = Uint8List(input.length);
    var offset = 0;
    var counter = 0;
    while (offset < input.length) {
      final blockInput = BytesBuilder(copy: false)
        ..add(_encKey)
        ..add(nonce)
        ..add([
          (counter >> 24) & 0xff,
          (counter >> 16) & 0xff,
          (counter >> 8) & 0xff,
          counter & 0xff,
        ]);
      final keystreamBlock = sha256.convert(blockInput.toBytes()).bytes;
      for (var i = 0; i < keystreamBlock.length && offset < input.length; i++) {
        output[offset] = input[offset] ^ keystreamBlock[i];
        offset++;
      }
      counter++;
    }
    return output;
  }

  Uint8List _computeMac(List<int> nonce, List<int> ciphertext) {
    final hmac = Hmac(sha256, _macKey);
    final data = BytesBuilder(copy: false)
      ..add(nonce)
      ..add(ciphertext);
    return Uint8List.fromList(hmac.convert(data.toBytes()).bytes);
  }

  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

class ProtocolMessageType {
  static const String hello = 'hello';
  static const String helloAck = 'hello_ack';
  static const String scan = 'scan';
  static const String scanAck = 'scan_ack';
  static const String countSync = 'count_sync';
  static const String countSyncAck = 'count_sync_ack';
  static const String ping = 'ping';
  static const String pong = 'pong';
}

class DiscoveredDesktop {
  const DiscoveredDesktop({
    required this.host,
    required this.port,
    required this.deviceName,
    required this.platform,
    required this.seenAt,
  });

  final String host;
  final int port;
  final String deviceName;
  final String platform;
  final DateTime seenAt;

  String get id => '$host:$port';

  Map<String, dynamic> toBeaconJson() => {
    'magic': kDiscoveryMagic,
    'port': port,
    'deviceName': deviceName,
    'platform': platform,
  };

  static DiscoveredDesktop? fromBeacon(String raw, String sourceAddress) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      if (map['magic'] != kDiscoveryMagic) return null;
      return DiscoveredDesktop(
        host: sourceAddress,
        port: (map['port'] as num?)?.toInt() ?? kDefaultWsPort,
        deviceName: (map['deviceName'] ?? 'Scanner Pro Desktop').toString(),
        platform: (map['platform'] ?? 'desktop').toString(),
        seenAt: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }
}
