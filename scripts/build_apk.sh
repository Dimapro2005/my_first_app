#!/usr/bin/env bash
set -euo pipefail

mkdir -p test
cat <<'EOF' > test/widget_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:manicure_app/main.dart';

void main() {
  testWidgets('smoke', (WidgetTester tester) async {
    await tester.pumpWidget(const ManicureNotebookApp());
    await tester.pump();
    expect(find.text('Блокнот мастера'), findsOneWidget);
  });
}
EOF

if [ ! -f "android/app/build.gradle" ] && [ ! -f "android/app/build.gradle.kts" ]; then
  flutter create --platforms=android --project-name manicure_app .
fi

flutter pub get

if [ -f "android/app/build.gradle.kts" ]; then
  python3 - <<'PY'
from pathlib import Path
p = Path("android/app/build.gradle.kts")
s = p.read_text(encoding="utf-8")
if "isCoreLibraryDesugaringEnabled" not in s:
    s = s.replace("compileOptions {", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", 1)
if "coreLibraryDesugaring(" not in s:
    s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
if "isMinifyEnabled" not in s:
    s = s.replace("release {", "release {\n            isMinifyEnabled = false\n            isShrinkResources = false", 1)
p.write_text(s, encoding="utf-8")
PY
elif [ -f "android/app/build.gradle" ]; then
  python3 - <<'PY'
from pathlib import Path
p = Path("android/app/build.gradle")
s = p.read_text(encoding="utf-8")
if "coreLibraryDesugaringEnabled" not in s:
    s = s.replace("compileOptions {", "compileOptions {\n        coreLibraryDesugaringEnabled true", 1)
if "coreLibraryDesugaring " not in s:
    s += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n}\n'
if "minifyEnabled" not in s:
    s = s.replace("release {", "release {\n            minifyEnabled false\n            shrinkResources false", 1)
p.write_text(s, encoding="utf-8")
PY
fi

python3 - <<'PY'
from pathlib import Path
m = Path("android/app/src/main/AndroidManifest.xml")
if m.exists():
    s = m.read_text(encoding="utf-8")
    perms = [
        "android.permission.POST_NOTIFICATIONS",
        "android.permission.SCHEDULE_EXACT_ALARM",
        "android.permission.USE_EXACT_ALARM",
        "android.permission.WAKE_LOCK",
        "android.permission.RECEIVE_BOOT_COMPLETED",
        "android.permission.VIBRATE",
        "android.permission.READ_CONTACTS",
        "android.permission.WRITE_CONTACTS",
        "android.permission.INTERNET",
    ]
    insert = "\n".join(f'    <uses-permission android:name="{x}" />' for x in perms if x not in s)
    if insert and "<application" in s:
        s = s.replace("<application", insert + "\n\n    <application", 1)
    m.write_text(s, encoding="utf-8")
PY

flutter build apk --release
