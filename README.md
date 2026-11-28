# FLauncher — NAS slideshow fork

A personal fork of [FLauncher](https://gitlab.com/flauncher/flauncher) 0.18.0 (GPL-3.0) for a 1 GB-RAM Android 9 TV
(MediaTek MT5862). Upstream's README follows below.

Changes in this fork:
- **No Firebase**: analytics, Crashlytics and Remote Config removed (upstream enables them by default). As a result
  the Unsplash wallpaper source is off. The INTERNET permission is declared directly (Firebase used to add it).
- **Slideshow wallpaper from a home server**: if `<app documents>/slideshow.json` exists, e.g.
  `{"url": "https://host/<path>", "list": "/api/list?album=screensaver", "interval": 30}`, the background shows a
  random photo from that server every `interval` seconds, only while the launcher is in the foreground. The list
  reply may be `{"keys": [...]}` or `{"items": [{"id": ...}]}`; photos come from `<url>/img/<id>?size=xl`, an optional
  caption (date taken, place) from `<url>/api/info?id=<id>`. The file is placed with root/adb; there is no settings UI.
- Wallpaper shows the whole photo over a blurred copy; image cache capped at 24 MiB; old photos evicted.
- Rows sit at the bottom of the screen; a category with an empty name has no title; the launcher doesn't list itself.
- Newly installed apps are appended to the first category automatically.
- `allowBackup=false` (the slideshow URL can be secret).
- Tests under `test/` still reference Firebase and are not maintained in this fork.

Build: Flutter **3.7.5**, JDK 17: `flutter build apk --release --target-platform android-arm`. Release signing reads
`android/key.properties` (not in git); CI (`.github/workflows/build.yml`) creates it from repository secrets.

---

# FLauncher
FLauncher is an open-source alternative launcher for Android TV, built with [Flutter](https://flutter.dev).

The project is still at an early development stage and may be unstable. It currently lacks testing on real devices and has only been tested on Chromecast with Google TV.

<a href="https://play.google.com/store/apps/details?id=me.efesser.flauncher">
 <img alt="Get it on Google Play" width="200" src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png"/>
</a>

## Features
- [x] No ads
- [x] Customizable categories
- [x] Manually reorder apps within categories
- [x] Wallpaper support
- [x] Open "Android Settings"
- [x] Open "App info"
- [x] Uninstall app
- [x] Clock
- [x] Switch between row and grid for categories
- [x] Support for non-TV (sideloaded) apps
- [x] Navigation sound feedback
- [ ] Force stop app

## Screenshots
|  |  |  |
|--|--|--|
| ![](screenshots/Screenshot_1624378896.png) | ![](screenshots/Screenshot_1624378921.png) | ![](screenshots/Screenshot_1624378938.png) |

## Set FLauncher as default launcher

### Method 1: remap the Home button
This is the "safer" and easiest way. Use [Button Mapper](https://play.google.com/store/apps/details?id=flar2.homebutton) to remap the Home button of the remote to launch FLauncher.

### Method 2: disable the default launcher
**:warning: Disclaimer :warning:**

**You are doing this at your own risk, and you'll be responsible in any case of malfunction on your device.**

The following commands have been tested on Chromecast with Google TV only. This may be different on other devices.

Once the default launcher is disabled, press the Home button on the remote, and you'll be prompted by the system to choose which app to set as default.

#### Disable default launcher
```shell
# Disable com.google.android.apps.tv.launcherx which is the default launcher on CCwGTV
$ adb shell pm disable-user --user 0 com.google.android.apps.tv.launcherx
# com.google.android.tungsten.setupwraith will then be used as a 'fallback' and will automatically
# re-enable the default launcher, so disable it as well
$ adb shell pm disable-user --user 0 com.google.android.tungsten.setupwraith
```

#### Re-enable default launcher
```shell
$ adb shell pm enable com.google.android.apps.tv.launcherx
$ adb shell pm enable com.google.android.tungsten.setupwraith
```

#### Known issues
On Chromecast with Google TV (maybe others), the "YouTube" remote button will stop working if the default launcher is disabled. As a workaround, you can use [Button Mapper](https://play.google.com/store/apps/details?id=flar2.homebutton) to remap it correctly.

## Wallpaper
Because Android's `WallpaperManager` is not available on some Android TV devices, FLauncher implements its own wallpaper management method.

Please note that changing wallpaper requires a file explorer to be installed on the device in order to pick a file.

<a href="https://www.buymeacoffee.com/etienn01" target="_blank"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" width="200"></a>
