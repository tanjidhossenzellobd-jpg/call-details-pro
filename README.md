# Call Details Pro (Flutter)

## APK banano (PC lagbe na, phone theke o hobe)
1. GitHub e notun repo banan, ei folder er shob file upload/push korun (.github folder shoho).
2. Repo -> Actions -> "Build APK" -> Run workflow (push korlei auto chole).
3. Shesh hole oi run er Artifacts theke `CallDetailsPro-apk` download kore app-release.apk install korun.

## PC te build
flutter create . --org com.hanifcalltrack --project-name calldetailspro --platforms android
cp app_pubspec.yaml pubspec.yaml && cp app_main.dart lib/main.dart
python3 tool/patch_android.py
flutter pub get && flutter build apk --release
