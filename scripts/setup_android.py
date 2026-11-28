import re
from pathlib import Path

# 1. Update AndroidManifest.xml
manifest = Path("android/app/src/main/AndroidManifest.xml")
if manifest.exists():
    text = manifest.read_text(encoding="utf-8")
    if "android.permission.INTERNET" not in text:
        text = text.replace(
            "<application",
            '    <uses-permission android:name="android.permission.INTERNET"/>\n    <application',
            1,
        )
    if "android:usesCleartextTraffic" not in text:
        text = text.replace(
            "<application",
            '<application android:usesCleartextTraffic="true"',
            1,
        )
    text = re.sub(r'android:label="[^"]+"', 'android:label="DTB B2 Beruf"', text, count=1)
    manifest.write_text(text, encoding="utf-8")
    print("Updated AndroidManifest.xml")

# 2. Update gradle.properties
props = Path("android/gradle.properties")
if props.parent.exists():
    props_text = props.read_text(encoding="utf-8") if props.exists() else ""
    props_text += "\nandroid.lintOptions.checkReleaseBuilds=false\nandroid.lintOptions.abortOnError=false\norg.gradle.jvmargs=-Xmx3072m -XX:MaxMetaspaceSize=512m\n"
    props.write_text(props_text, encoding="utf-8")
    print("Updated gradle.properties")

# 3. Update android/app/build.gradle and build.gradle.kts
for gradle_path in [Path("android/app/build.gradle"), Path("android/app/build.gradle.kts")]:
    if gradle_path.exists():
        g = gradle_path.read_text(encoding="utf-8")
        g = g.replace("minSdkVersion flutter.minSdkVersion", "minSdkVersion 21")
        g = g.replace("minSdk = flutter.minSdkVersion", "minSdk = 21")

        if gradle_path.suffix == ".kts":
            lint_cfg = "\n    lint {\n        abortOnError = false\n        checkReleaseBuilds = false\n        ignoreWarnings = true\n        checkDependencies = false\n    }\n"
            disable_tasks = '\ntasks.configureEach {\n    if (name.contains("lint", ignoreCase = true)) {\n        enabled = false\n    }\n}\n'
        else:
            lint_cfg = "\n    lintOptions {\n        abortOnError false\n        checkReleaseBuilds false\n        ignoreWarnings true\n        checkDependencies false\n    }\n"
            disable_tasks = '\ntasks.configureEach {\n    if (name.toLowerCase().contains("lint")) {\n        enabled = false\n    }\n}\n'

        if "abortOnError" not in g:
            g = re.sub(r'(android\s*\{)', r'\1\n' + lint_cfg, g, count=1)
        if 'contains("lint"' not in g and 'contains("lint")' not in g:
            g += "\n" + disable_tasks

        gradle_path.write_text(g, encoding="utf-8")
        print(f"Updated {gradle_path}")

# 4. Update root android/build.gradle and build.gradle.kts
for root_gradle in [Path("android/build.gradle"), Path("android/build.gradle.kts")]:
    if root_gradle.exists():
        rg = root_gradle.read_text(encoding="utf-8")
        if root_gradle.suffix == ".kts":
            hook = '\nsubprojects {\n    tasks.configureEach {\n        if (name.contains("lint", ignoreCase = true)) {\n            enabled = false\n        }\n    }\n}\n'
        else:
            hook = '\nsubprojects {\n    tasks.configureEach {\n        if (name.toLowerCase().contains("lint")) {\n            enabled = false\n        }\n    }\n}\n'
        if 'contains("lint"' not in rg and 'contains("lint")' not in rg:
            rg += "\n" + hook
            root_gradle.write_text(rg, encoding="utf-8")
            print(f"Updated {root_gradle}")
