import 'dart:io';
import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final dirPath = Platform.environment['R2_SCREEN_DIR'] ?? 'evidence/screens';
  final allowOverwrite = Platform.environment['R2_ALLOW_OVERWRITE'] == '1';
  final output = Directory(dirPath)..createSync(recursive: true);
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes, [Map<String, Object?>? args]) async {
      if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(name) || bytes.isEmpty) {
        return false;
      }
      final file = File('${output.path}/$name.png');
      if (file.existsSync() && !allowOverwrite) return false;
      await file.writeAsBytes(bytes, flush: true);
      return true;
    },
    responseDataCallback: (_) async {},
  );
}
