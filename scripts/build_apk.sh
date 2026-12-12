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

# Языковые данные для офлайн OCR (русский + английский), качаются при сборке
mkdir -p assets/tessdata
if [ ! -f "assets/tessdata/rus.traineddata" ]; then
  curl -sL -o assets/tessdata/rus.traineddata https://github.com/tesseract-ocr/tessdata_fast/raw/main/rus.traineddata
fi
if [ ! -f "assets/tessdata/eng.traineddata" ]; then
  curl -sL -o assets/tessdata/eng.traineddata https://github.com/tesseract-ocr/tessdata_fast/raw/main/eng.traineddata
fi

flutter pub get

# Репозиторий jitpack нужен для нативной библиотеки tesseract
if [ -f "android/settings.gradle.kts" ]; then
  python3 - <<'PY'
from pathlib import Path
p = Path("android/settings.gradle.kts")
s = p.read_text(encoding="utf-8")
if "jitpack" not in s:
    s = s.replace("google()", 'google()\n        maven { url = uri("https://jitpack.io") }', 1)
    p.write_text(s, encoding="utf-8")
PY
fi

# Патч старого OCR-плагина под современный Android Gradle Plugin
python3 - <<'PY'
import glob, re
from pathlib import Path
for bg in glob.glob(str(Path.home() / ".pub-cache/hosted/pub.dev/flutter_tesseract_ocr-*/android/build.gradle")):
    p = Path(bg)
    s = p.read_text(encoding="utf-8")
    man = p.parent / "src/main/AndroidManifest.xml"
    pkg = "com.example.flutter_tesseract_ocr"
    if man.exists():
        m = re.search(r'package="([^"]+)"', man.read_text(encoding="utf-8"))
        if m: pkg = m.group(1)
    if "namespace" not in s:
        s = s.replace("android {", 'android {\n    namespace "%s"' % pkg, 1)
    s = re.sub(r"compileSdkVersion \d+", "compileSdkVersion 34", s)
    s = re.sub(r"compileSdk \d+", "compileSdk 34", s)
    p.write_text(s, encoding="utf-8")
PY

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
