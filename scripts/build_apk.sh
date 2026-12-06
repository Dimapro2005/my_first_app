#!/usr/bin/env bash
set -euo pipefail

echo "=== 1. Создаем чистый Android-проект ==="
rm -rf /tmp/clean_app
mkdir -p /tmp/clean_app
cd /tmp/clean_app

flutter create --org com.example --project-name manicure_app --platforms=android .

cp "$GITHUB_WORKSPACE/pubspec.yaml" /tmp/clean_app/pubspec.yaml
rm -rf /tmp/clean_app/lib/*
cp -r "$GITHUB_WORKSPACE/lib/." /tmp/clean_app/lib/

cat <<'EOF' > /tmp/clean_app/test/widget_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:manicure_app/main.dart';

void main() {
  testWidgets('ManicureApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ManicureApp());
    expect(find.byType(ManicureApp), findsOneWidget);
  });
}
EOF

echo "=== 2. Настраиваем Gradle (desugaring) и права Android ==="
python3 - <<'EOF'
from pathlib import Path

app_dir = Path("/tmp/clean_app/android/app")
kts = app_dir / "build.gradle.kts"
groovy = app_dir / "build.gradle"

if kts.exists():
    text = kts.read_text(encoding="utf-8")
    if "isCoreLibraryDesugaringEnabled" not in text:
        text = text.replace(
            "compileOptions {",
            "compileOptions {\n        isCoreLibraryDesugaringEnabled = true",
            1,
        )
    if "desugar_jdk_libs" not in text:
        if "dependencies {" in text:
            text = text.replace(
                "dependencies {",
                'dependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")',
                1,
            )
        else:
            text += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    kts.write_text(text, encoding="utf-8")

elif groovy.exists():
    text = groovy.read_text(encoding="utf-8")
    if "coreLibraryDesugaringEnabled" not in text:
        text = text.replace(
            "compileOptions {",
            "compileOptions {\n        coreLibraryDesugaringEnabled true",
            1,
        )
    if "desugar_jdk_libs" not in text:
        if "dependencies {" in text:
            text = text.replace(
                "dependencies {",
                "dependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'",
                1,
            )
        else:
            text += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
    groovy.write_text(text, encoding="utf-8")

manifest = app_dir / "src/main/AndroidManifest.xml"
if manifest.exists():
    m_text = manifest.read_text(encoding="utf-8")
    perms = [
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>',
        '<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>',
        '<uses-permission android:name="android.permission.USE_EXACT_ALARM"/>',
        '<uses-permission android:name="android.permission.VIBRATE"/>',
    ]
    insert = "\n    ".join(p for p in perms if p not in m_text)
    if insert:
        m_text = m_text.replace("<application", f"    {insert}\n    <application", 1)
        manifest.write_text(m_text, encoding="utf-8")
EOF

echo "=== 3. Устанавливаем пакеты и проверяем код ==="
flutter pub get
flutter analyze --no-fatal-infos

echo "=== 4. Собираем release APK ==="
flutter build apk --release

mkdir -p "$GITHUB_WORKSPACE/build/app/outputs/flutter-apk"
cp /tmp/clean_app/build/app/outputs/flutter-apk/app-release.apk \
   "$GITHUB_WORKSPACE/build/app/outputs/flutter-apk/app-release.apk"

echo "=== Готово! APK успешно собран ==="
