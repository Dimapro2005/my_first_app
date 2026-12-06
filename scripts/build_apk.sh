#!/usr/bin/env bash
set -euo pipefail

cat <<'EOF' > test/widget_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:manicure_app/main.dart';

void main() {
  testWidgets('App starts', (WidgetTester tester) async {
    await tester.pumpWidget(const ManicureApp());
    expect(find.text('Блокнот мастера'), findsOneWidget);
  });
}
EOF

flutter pub get
flutter analyze --no-fatal-infos || true
flutter build apk --release
