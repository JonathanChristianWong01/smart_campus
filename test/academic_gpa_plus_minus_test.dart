import 'package:flutter_test/flutter_test.dart';

import '../tool/gpa_plus_check.dart' show gpaPlusCases;

void main() {
  for (final entry in gpaPlusCases.entries) {
    test(entry.key, entry.value);
  }
}
