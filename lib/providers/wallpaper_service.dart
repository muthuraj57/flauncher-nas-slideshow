/*
 * FLauncher
 * Copyright (C) 2021  Étienne Fesser
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flauncher/flauncher_channel.dart';
import 'package:flauncher/gradients.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/unsplash_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

class WallpaperService extends ChangeNotifier with WidgetsBindingObserver {
  final ImagePicker _imagePicker;
  final FLauncherChannel _fLauncherChannel;
  final UnsplashService _unsplashService;
  late SettingsService _settingsService;

  late final File _wallpaperFile;
  Uint8List? _wallpaper;

  Uint8List? get wallpaperBytes => _wallpaper;

  // Local build: false until the saved wallpaper / cached slideshow photo has been read, so the first frames
  // are black instead of a flash of the blue default gradient.
  bool _ready = false;

  bool get ready => _ready;

  // True while a slideshow is configured but no photo is known yet (first start, nothing cached): the
  // launcher then shows a black background with a small spinner instead of the gradient.
  bool get waitingForSlideshow => _slideshowUrl != null && _wallpaper == null && !_slideshowGaveUp;

  // Caption for the slideshow photo (local build): date + time taken and place, from <url>/api/info?id=<key>
  // (Family Slideshow / Fam Ties services). Null when unknown or the server has no /api/info.
  String? captionDate;
  String? captionPlace;
  bool _infoSupported = false;

  FLauncherGradient get gradient => FLauncherGradients.all.firstWhere(
        (gradient) => gradient.uuid == _settingsService.gradientUuid,
        orElse: () => FLauncherGradients.greatWhale,
      );

  set settingsService(SettingsService settingsService) => _settingsService = settingsService;

  WallpaperService(this._imagePicker, this._fLauncherChannel, this._unsplashService) {
    _init();
  }

  Future<void> _init() async {
    final directory = await getApplicationDocumentsDirectory();
    _wallpaperFile = File("${directory.path}/wallpaper");
    _cacheFile = File("${directory.path}/slideshow-last.jpg");
    _cacheInfoFile = File("${directory.path}/slideshow-last.json");
    try {
      if (await _wallpaperFile.exists()) {
        _wallpaper = await _wallpaperFile.readAsBytes();
      }
      if (_readSlideshowConfig(directory)) {
        await _loadCachedSlide();
      }
    } catch (e) {
      debugPrint("wallpaper init: $e");
    }
    _ready = true;
    notifyListeners();
    if (_slideshowUrl != null) {
      WidgetsBinding.instance.addObserver(this);
      _startSlideshow();
    }
  }

  // ---- NAS slideshow wallpaper (local addition for the Avion TV) ----
  // If <app documents>/slideshow.json exists, e.g. {"url": "http://nas.local:5859", "interval": 30,
  // "list": "/api/list"} ("list" optional; the reply may be {"keys": [..]} (family slideshow) or
  // {"items": [{"id": ..}]} (Fam Ties / Family Slideshow services, e.g. "/api/list?album=screensaver")),
  // the background shows the next photo from that slideshow server (/api/list + /img/<key>?size=xl) every
  // `interval` seconds, but only while the launcher is in the foreground. The picked wallpaper/gradient is
  // the fallback while the NAS is unreachable.
  String? _slideshowUrl;
  int _slideshowInterval = 30;
  String _slideshowList = "/api/list";
  Timer? _slideshowTimer;
  List<int> _slideshowKeys = [];
  int _slideshowIndex = 0;
  DateTime _slideshowListTime = DateTime.fromMillisecondsSinceEpoch(0);
  bool _slideshowBusy = false;
  // Boot: Wi-Fi/NAS usually come up 20-40 s after the launcher. Until the first photo arrives, retry every
  // 5 s instead of waiting a whole interval; after 2 minutes without any photo, fall back to the gradient.
  Timer? _retryTimer;
  final DateTime _startTime = DateTime.now();
  bool _gotSlide = false;
  bool _slideshowGaveUp = false;
  // Last slideshow photo, kept so a restart shows it at once (offline too). Written at most every 10
  // minutes (eMMC wear: one 300 KB write per 30 s photo would be ~0.9 GB/day).
  late final File _cacheFile;
  late final File _cacheInfoFile;
  DateTime _cacheTime = DateTime.fromMillisecondsSinceEpoch(0);
  final HttpClient _http = HttpClient()..connectionTimeout = Duration(seconds: 10);

  bool _readSlideshowConfig(Directory directory) {
    final config = File("${directory.path}/slideshow.json");
    if (!config.existsSync()) return false;
    try {
      final json = jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
      final url = (json["url"] as String?)?.trim();
      if (url == null || url.isEmpty) return false;
      _slideshowUrl = url.endsWith("/") ? url.substring(0, url.length - 1) : url;
      _slideshowInterval = max(10, (json["interval"] as num?)?.toInt() ?? 30);
      _slideshowList = (json["list"] as String?) ?? "/api/list";
      return true;
    } catch (e) {
      debugPrint("slideshow.json unreadable: $e");
      _slideshowUrl = null;
      return false;
    }
  }

  Future<void> _loadCachedSlide() async {
    try {
      if (!await _cacheFile.exists()) return;
      final bytes = await _cacheFile.readAsBytes();
      if (bytes.isEmpty) return;
      _wallpaper = bytes;
      if (await _cacheInfoFile.exists()) {
        final info = jsonDecode(await _cacheInfoFile.readAsString()) as Map<String, dynamic>;
        captionDate = info["date"] as String?;
        captionPlace = info["place"] as String?;
      }
    } catch (e) {
      debugPrint("slideshow cache unreadable: $e"); // fine: wait for the server
    }
  }

  Future<void> _saveCachedSlide(Uint8List bytes) async {
    if (DateTime.now().difference(_cacheTime) < Duration(minutes: 10)) return;
    _cacheTime = DateTime.now();
    try {
      // write + rename: a power cut mid-write must not leave a half picture as the boot wallpaper
      final tmp = File("${_cacheFile.path}.tmp");
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(_cacheFile.path);
      final infoTmp = File("${_cacheInfoFile.path}.tmp");
      await infoTmp.writeAsString(jsonEncode({"date": captionDate, "place": captionPlace}), flush: true);
      await infoTmp.rename(_cacheInfoFile.path);
    } catch (e) {
      debugPrint("slideshow cache write: $e");
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_slideshowUrl == null) return;
    if (state == AppLifecycleState.resumed) {
      _startSlideshow();
    } else {
      _slideshowTimer?.cancel();
      _slideshowTimer = null;
      _retryTimer?.cancel();
      _retryTimer = null;
    }
  }

  void _startSlideshow() {
    _slideshowTimer?.cancel();
    _slideshowTimer = Timer.periodic(Duration(seconds: _slideshowInterval), (_) => _nextSlide());
    _nextSlide();
  }

  Future<Uint8List?> _get(String path) async {
    final request = await _http.getUrl(Uri.parse("$_slideshowUrl$path")).timeout(Duration(seconds: 15));
    final response = await request.close().timeout(Duration(seconds: 30));
    if (response.statusCode != 200) {
      await response.drain();
      return null;
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(Duration(seconds: 30))) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  Future<void> _nextSlide() async {
    if (_slideshowBusy) return;
    _slideshowBusy = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    try {
      if (_slideshowKeys.isEmpty || DateTime.now().difference(_slideshowListTime) > Duration(hours: 6)) {
        final body = await _get(_slideshowList);
        if (body != null) {
          final reply = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          _infoSupported = reply["items"] != null;
          final keys = reply["keys"] != null
              ? (reply["keys"] as List).cast<num>()
              : (reply["items"] as List).map((i) => (i as Map<String, dynamic>)["id"] as num).toList();
          if (keys.isNotEmpty) {
            _slideshowKeys = keys.map((k) => k.toInt()).toList()..shuffle();
            _slideshowIndex = 0;
            _slideshowListTime = DateTime.now();
          }
        }
      }
      if (_slideshowKeys.isEmpty) return;
      final key = _slideshowKeys[_slideshowIndex % _slideshowKeys.length];
      _slideshowIndex++;
      final bytes = await _get("/img/$key?size=xl");
      if (bytes != null && bytes.isNotEmpty) {
        final old = _wallpaper;
        if (old != null) {
          // drop the previous photo's decoded images now (both sizes used by flauncher.dart)
          ResizeImage(MemoryImage(old), width: 1280).evict();
          ResizeImage(MemoryImage(old), width: 48).evict();
        }
        _wallpaper = bytes;
        captionDate = null;
        captionPlace = null;
        if (_infoSupported) await _loadCaption(key);
        _gotSlide = true;
        _slideshowGaveUp = false;
        notifyListeners();
        await _saveCachedSlide(bytes);
      }
    } catch (e) {
      debugPrint("slideshow: $e"); // NAS/Wi-Fi down: keep the current picture, retry next tick
    } finally {
      _slideshowBusy = false;
      _scheduleBootRetry();
    }
  }

  void _scheduleBootRetry() {
    if (_gotSlide || _slideshowTimer == null) return; // got a photo, or launcher in the background
    if (DateTime.now().difference(_startTime) > Duration(minutes: 2)) {
      if (_wallpaper == null && !_slideshowGaveUp) {
        _slideshowGaveUp = true; // no cache, no server: show the gradient, keep trying every interval
        notifyListeners();
      }
      return;
    }
    _retryTimer = Timer(Duration(seconds: 5), _nextSlide);
  }

  static const _months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

  Future<void> _loadCaption(int key) async {
    try {
      final body = await _get("/api/info?id=$key");
      if (body == null) return;
      final info = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
      final t = (info["t"] as num?)?.toInt() ?? 0;
      if (t > 0) {
        // Synology stores the local time taken as if it were UTC -> read it back as UTC
        final d = DateTime.fromMillisecondsSinceEpoch(t * 1000, isUtc: true);
        final h12 = (d.hour + 11) % 12 + 1;
        final mm = d.minute.toString().padLeft(2, "0");
        captionDate = "${d.day} ${_months[d.month - 1]} ${d.year}  $h12:$mm ${d.hour < 12 ? "AM" : "PM"}";
      }
      final p = (info["p"] as String?)?.trim() ?? "";
      captionPlace = p.isEmpty ? null : p;
    } catch (e) {
      debugPrint("slideshow caption: $e"); // photo without caption is fine
    }
  }

  @override
  void dispose() {
    _slideshowTimer?.cancel();
    _retryTimer?.cancel();
    if (_slideshowUrl != null) WidgetsBinding.instance.removeObserver(this);
    _http.close(force: true);
    super.dispose();
  }

  Future<void> pickWallpaper() async {
    if (!await _fLauncherChannel.checkForGetContentAvailability()) {
      throw NoFileExplorerException();
    }
    final pickedFile = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (pickedFile != null) {
      final bytes = await pickedFile.readAsBytes();
      await _wallpaperFile.writeAsBytes(bytes);
      _wallpaper = bytes;
      captionDate = captionPlace = null; // a picked picture has no slideshow caption
      await _settingsService.setUnsplashAuthor(null);
      notifyListeners();
    }
  }

  Future<void> randomFromUnsplash(String query) async {
    final photo = await _unsplashService.randomPhoto(query);
    final bytes = await _unsplashService.downloadPhoto(photo);
    await _wallpaperFile.writeAsBytes(bytes);
    _wallpaper = bytes;
    await _settingsService
        .setUnsplashAuthor(jsonEncode({"username": photo.username, "link": photo.userLink.toString()}));
    notifyListeners();
  }

  Future<List<Photo>> searchFromUnsplash(String query) => _unsplashService.searchPhotos(query);

  Future<void> setFromUnsplash(Photo photo) async {
    final bytes = await _unsplashService.downloadPhoto(photo);
    await _wallpaperFile.writeAsBytes(bytes);
    _wallpaper = bytes;
    await _settingsService
        .setUnsplashAuthor(jsonEncode({"username": photo.username, "link": photo.userLink.toString()}));
    notifyListeners();
  }

  Future<void> setGradient(FLauncherGradient fLauncherGradient) async {
    if (await _wallpaperFile.exists()) {
      await _wallpaperFile.delete();
    }
    _wallpaper = null;
    captionDate = captionPlace = null;
    _settingsService.setUnsplashAuthor(null);
    _settingsService.setGradientUuid(fLauncherGradient.uuid);
    notifyListeners();
  }
}

class NoFileExplorerException implements Exception {}
