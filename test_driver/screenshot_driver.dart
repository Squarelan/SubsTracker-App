import 'dart:io';
import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final output = Directory('evidence/screens')..createSync(recursive: true);
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes, [Map<String, Object?>? args]) async {
      if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(name) || bytes.isEmpty) {
        return false;
      }
      final file = File('${output.path}/$name.png');
      if (file.existsSync()) return false;
      await file.writeAsBytes(bytes, flush: true);
      return true;
    },
    responseDataCallback: (_) async {},
  );
}
