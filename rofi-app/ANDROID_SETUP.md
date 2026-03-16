# Android Setup — Samsung S24 Ultra / Android 14 / One UI 6.1

## Permessi (AndroidManifest.xml)

Apri android/app/src/main/AndroidManifest.xml
Aggiungi PRIMA di <application>:

    <uses-permission android:name="android.permission.INTERNET" />

Solo questo. Il pacchetto `nsd` usa Android NsdManager internamente e non
richiede CHANGE_WIFI_MULTICAST_STATE (che invece serviva con multicast_dns raw).

## minSdkVersion (build.gradle)

In android/app/build.gradle assicurati:

    minSdkVersion 23    ← richiesto da flutter_secure_storage
    targetSdkVersion 34 ← Android 14

## Samsung One UI — Ottimizzazione batteria

One UI aggressivo può sospendere l'app in background.
Se il discovery non funziona:
  Impostazioni → App → Rofi Remote → Batteria → "Non ottimizzare"

## Build e installazione

    flutter pub get
    flutter build apk --release
    adb install build/app/outputs/flutter-apk/app-release.apk

## Se mDNS non funziona (fallback)

Inserisci l'IP del PC manualmente in Impostazioni.
Per trovare l'IP del PC:
    ip addr show | grep "inet " | grep -v 127
