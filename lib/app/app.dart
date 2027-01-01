import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/system_categories.dart';
import '../core/theme/app_theme.dart';
import '../features/picker/external_media_picker_page.dart';
import 'app_shell.dart';
import 'providers.dart';

class StarfolioApp extends ConsumerWidget {
  const StarfolioApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final pickerRequest = ref.watch(externalPickerRequestProvider).valueOrNull;
    final home = (pickerRequest != null && pickerRequest.isPickerMode)
        ? ExternalMediaPickerPage(request: pickerRequest)
        : const AppShell();

    return MaterialApp(
      title: AppDefaults.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      home: home,
    );
  }
}
