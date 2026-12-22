// Homelab : télécommande SSH d'un serveur toujours allumé et d'une tour
// allumée à la demande. Voir app/README.md.
import 'dart:async';

import 'package:flutter/material.dart';

import 'src/dashboard_screen.dart';
import 'src/setup_screen.dart';
import 'src/store.dart';

void main() => runApp(const HomelabApp());

class HomelabApp extends StatelessWidget {
  const HomelabApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF9E9E9E),
      brightness: Brightness.dark,
    ).copyWith(surface: Colors.black);
    return MaterialApp(
      title: 'Homelab',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: scheme, scaffoldBackgroundColor: Colors.black),
      home: const Root(),
    );
  }
}

/// Charge la clé et les réglages, puis affiche la configuration ou le tableau de bord.
class Root extends StatefulWidget {
  const Root({super.key});

  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  AppData? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = await Store.load();
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _error = 'Stockage illisible : $e');
    }
  }

  Future<void> _reset({required bool all}) async {
    if (all) {
      await Store.clear();
    } else {
      await Store.forgetServer();
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (_error != null) {
      return Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(_error!))));
    }
    if (data == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!data.ready) {
      return SetupScreen(initial: data, onDone: (d) => setState(() => _data = d));
    }
    return DashboardScreen(data: data, onReset: _reset, onStoreChanged: () => unawaited(_load()));
  }
}
