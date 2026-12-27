import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
      responseDataCallback: (data) async {
        final outPath = Platform.environment['V12_REPORT_PATH'] ??
            'build/v12_profile_report.json';
        final file = File(outPath);
        await file.parent.create(recursive: true);
        await file.writeAsString(
          const JsonEncoder.withIndent('  ').convert(data ?? const {}),
        );
      },
    );
