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

import 'dart:typed_data';
import 'dart:ui';

import 'package:flauncher/custom_traversal_policy.dart';
import 'package:flauncher/database.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/wallpaper_service.dart';
import 'package:flauncher/widgets/apps_grid.dart';
import 'package:flauncher/widgets/category_row.dart';
import 'package:flauncher/widgets/settings/settings_panel.dart';
import 'package:flauncher/widgets/time_widget.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class FLauncher extends StatelessWidget {
  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
        policy: RowByRowTraversalPolicy(),
        child: Stack(
          children: [
            Consumer<WallpaperService>(
              // first frames (wallpaper not read yet) and "slideshow, nothing cached yet": black + small
              // spinner where the native boot splash draws its ring (people must see the TV is starting)
              builder: (_, wallpaper, __) =>
                  !wallpaper.ready || (wallpaper.wallpaperBytes == null && wallpaper.waitingForSlideshow)
                      ? Container(
                          key: Key("background"),
                          color: Colors.black,
                          alignment: Alignment.center,
                          child: SizedBox(
                            width: 36,
                            height: 36,
                            child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white70),
                          ),
                        )
                      : _wallpaper(context, wallpaper.wallpaperBytes, wallpaper.gradient.gradient),
            ),
            // local build: photo caption (date + time, place) bottom right, just above the app row
            Consumer<WallpaperService>(
              builder: (_, wallpaper, __) => Positioned(
                right: 40,
                bottom: 150,
                // Material: outside the Scaffold, Text would get Flutter's "no style" yellow underline
                child: Material(
                  type: MaterialType.transparency,
                  child: _caption(wallpaper.captionDate, wallpaper.captionPlace),
                ),
              ),
            ),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: _appBar(context),
              body: Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Consumer<AppsService>(
                  // local build: categories sit at the BOTTOM of the screen (photo wallpaper stays visible)
                  builder: (context, appsService, _) => appsService.initialized
                      ? LayoutBuilder(
                          builder: (context, constraints) => SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minHeight: constraints.maxHeight),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [_categories(appsService.categoriesWithApps), SizedBox(height: 16)],
                              ),
                            ),
                          ),
                        )
                      : _emptyState(context),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _categories(List<CategoryWithApps> categoriesWithApps) => Column(
        mainAxisSize: MainAxisSize.min,
        children: categoriesWithApps.map((categoryWithApps) {
          switch (categoryWithApps.category.type) {
            case CategoryType.row:
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: CategoryRow(
                    key: Key(categoryWithApps.category.id.toString()),
                    category: categoryWithApps.category,
                    applications: categoryWithApps.applications),
              );
            case CategoryType.grid:
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: AppsGrid(
                    key: Key(categoryWithApps.category.id.toString()),
                    category: categoryWithApps.category,
                    applications: categoryWithApps.applications),
              );
          }
        }).toList(),
      );

  AppBar _appBar(BuildContext context) => AppBar(
        actions: [
          Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: 2.0,
                top: 18.0,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 2, sigmaY: 2, tileMode: TileMode.decal),
                  child: Icon(Icons.settings_outlined, color: Colors.black54),
                ),
              ),
              IconButton(
                padding: EdgeInsets.all(2),
                constraints: BoxConstraints(),
                splashRadius: 20,
                icon: Icon(Icons.settings_outlined),
                onPressed: () => showDialog(context: context, builder: (_) => SettingsPanel()),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(left: 16, right: 32),
            child: Align(
              alignment: Alignment.center,
              child: TimeWidget(),
            ),
          ),
        ],
      );

  // local build: the whole photo (contain) over a blurred, darkened copy of itself (cover). The blur is cheap: the
  // copy is decoded at 48 px wide and scaled up (no blur shader for the weak TV GPU).
  static const _captionShadows = [
    Shadow(color: Colors.black, offset: Offset(0, 1), blurRadius: 4),
    Shadow(color: Colors.black54, blurRadius: 12),
  ];

  Widget _captionLine(String text, IconData icon) => Padding(
        padding: EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text,
                style: TextStyle(color: Colors.white, fontSize: 20, letterSpacing: 0.4, shadows: _captionShadows)),
            SizedBox(width: 10),
            Icon(icon, color: Colors.white, size: 22, shadows: _captionShadows),
          ],
        ),
      );

  Widget _caption(String? date, String? place) => AnimatedOpacity(
        opacity: (date != null || place != null) ? 1 : 0,
        duration: Duration(milliseconds: 500),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (date != null) _captionLine(date, Icons.calendar_today),
            if (place != null) _captionLine(place, Icons.place),
          ],
        ),
      );

  Widget _wallpaper(BuildContext context, Uint8List? wallpaperImage, Gradient gradient) => wallpaperImage != null
      ? RepaintBoundary(
          key: Key("background"),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(wallpaperImage,
                  gaplessPlayback: true, cacheWidth: 48, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
              Container(color: Colors.black.withOpacity(0.35)),
              Image.memory(wallpaperImage, gaplessPlayback: true, cacheWidth: 1280, fit: BoxFit.contain),
            ],
          ),
        )
      : Container(key: Key("background"), decoration: BoxDecoration(gradient: gradient));

  Widget _emptyState(BuildContext context) => Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text("Loading...", style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
      );
}
