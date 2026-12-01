import 'package:flutter/material.dart' as flutter_material;
import 'package:tiamat/config/config.dart';
import 'package:tiamat/config/style/theme_dark.dart';
import 'package:tiamat/config/style/theme_light.dart';
import 'package:tiamat/config/style/theme_you.dart';
import 'package:widgetbook/widgetbook.dart';
import 'package:widgetbook_annotation/widgetbook_annotation.dart' as widgetbook;
import 'dart:io' show Platform;
import 'widgetbook.directories.g.dart';

void main() {
  flutter_material.runApp(WidgetbookApp());
}

@widgetbook.App()
class WidgetbookApp extends flutter_material.StatelessWidget {
  WidgetbookApp({super.key});

  final ThemeAddon themes = MaterialThemeAddon(themes: [
    WidgetbookTheme(
      name: "Dark",
      data: flutter_material.ThemeData.dark(),
    ),
    WidgetbookTheme(
      name: "Dark (Glass)",
      data: flutter_material.ThemeData.dark(),
    ),
    WidgetbookTheme(
      name: "Light",
      data: flutter_material.ThemeData.light(),
    ),
    WidgetbookTheme(
      name: "Light (Glass)",
      data: flutter_material.ThemeData.light(),
    ),
  ]);

  @override
  flutter_material.Widget build(flutter_material.BuildContext context) {
    return Widgetbook.material(
      directories: directories,
      addons: [themes],
    );
  }
}
