#!/usr/bin/env bash
set -euo pipefail

mkdir -p test
cat <<'EOF' > test/widget_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:manicure_app/main.dart';

void main() {
  testWidgets('ManicureApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ManicureApp());
    await tester.pump();
    expect(find.text('Блокнот мастера'), findsOneWidget);
  });
}
EOF

if [ ! -f "android/app/build.gradle" ] && [ ! -f "android/app/build.gradle.kts" ]; then
  flutter create --platforms=android --project-name manicure_app .
fi

flutter pub get
flutter build apk --release
