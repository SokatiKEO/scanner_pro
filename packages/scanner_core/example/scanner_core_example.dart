import 'package:scanner_core/scanner_core.dart';

void main() {
  final creds = PairingCredentials(
    host: '192.168.1.10',
    port: kDefaultWsPort,
    sharedSecret: PairingCredentials.generateSecretKey(),
    pin: PairingCredentials.generatePin(),
    deviceName: 'Scanner Pro Desktop',
  );
  print(creds.toQrPayload());
}
