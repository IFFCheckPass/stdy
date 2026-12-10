import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/library_page.dart';
import 'features/mistakes_page.dart';
import 'features/settings_page.dart';
import 'features/today_page.dart';
import 'ui/theme.dart';

class ReciteApp extends StatelessWidget {
  const ReciteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '背得',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  static const _pages = [
    TodayPage(),
    LibraryPage(),
    MistakesPage(),
    SettingsPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(child: _pages[_index]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today_outlined), label: '今日'),
          NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: '资料库'),
          NavigationDestination(icon: Icon(Icons.edit_note_outlined), label: '错字本'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: '设置'),
        ],
      ),
    );
  }
}
