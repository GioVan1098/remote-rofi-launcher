# Android Setup — Samsung S24 Ultra / Android 14 / One UI 6.1

## Permissions (AndroidManifest.xml)

Add before `<application>` in `android/app/src/main/AndroidManifest.xml`:

    <uses-permission android:name="android.permission.INTERNET" />

The `nsd` package uses Android NsdManager internally and does not require
`CHANGE_WIFI_MULTICAST_STATE` (only needed with raw multicast_dns sockets).

## minSdkVersion (build.gradle)

In `android/app/build.gradle`:

    minSdk = 23     // required by flutter_secure_storage
    targetSdk = 34  // Android 14

## Samsung One UI — Battery optimization

One UI may suspend background network operations aggressively.
If discovery fails on launch:
  Settings → Apps → Rofi Remote → Battery → Unrestricted

## Build and install

    flutter pub get
    flutter build apk --release
    adb install build/app/outputs/flutter-apk/app-release.apk

## mDNS fallback

If mDNS discovery fails, enter the PC IP manually in Settings.
To find the PC IP:
    ip addr show | grep "inet " | grep -v 127
