import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/main_shell.dart';
import 'services/vocab_repository.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: HakimiColors.bgVoid,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const HakimiVocabApp());
}

class HakimiVocabApp extends StatelessWidget {
  const HakimiVocabApp({
    super.key,
    this.repository,
  });

  final VocabRepository? repository;

  @override
  Widget build(BuildContext context) {
    final repo = repository ?? SqliteVocabRepository();
    return MaterialApp(
      title: 'HakimiVocab',
      debugShowCheckedModeBanner: false,
      theme: HakimiTheme.darkTheme,
      home: MainShell(repository: repo),
    );
  }
}
