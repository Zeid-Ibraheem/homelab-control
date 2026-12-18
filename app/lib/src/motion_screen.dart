// Détection de mouvement : liste des mouvements (sous la vidéo en direct) et
// visionneuse des photos d'un mouvement. Tout passe par la clé « actions » :
// « motion-events » pour la liste, « motion-picture » pour chaque photo.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'api.dart';
import 'format.dart';
import 'ssh_link.dart';

/// Liste des derniers mouvements, rafraîchie toute seule.
class MotionEventList extends StatefulWidget {
  const MotionEventList({super.key, required this.link});

  final SshLink link;

  @override
  State<MotionEventList> createState() => _MotionEventListState();
}

class _MotionEventListState extends State<MotionEventList> {
  /// Une connexion SSH par rafraîchissement : assez souvent pour voir un
  /// passage en cours, sans charger le serveur.
  static const _refreshEvery = Duration(seconds: 20);
  static const _count = 50;

  MotionEvents? _data;
  String? _error;
  bool _loading = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _timer = Timer.periodic(_refreshEvery, (_) => unawaited(_load()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final reply = Reply.parse(await widget.link.run(Cmd.motionEvents(_count)));
      if (!reply.ok) throw LinkError(capitalize(reply.message));
      final data = MotionEvents.fromReply(reply);
      if (mounted) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = _data;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              data == null || data.enabled ? 'Mouvements détectés' : 'Mouvements détectés (détection coupée)',
              style: theme.textTheme.titleSmall,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ),
          if (data == null && _error == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (data != null && data.events.isEmpty)
            const ListTile(title: Text('Aucun mouvement enregistré.')),
          if (data != null)
            for (final e in data.events) _tile(context, data, e),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, MotionEvents data, MotionEvent e) {
    final ongoing = data.ongoing(e);
    final theme = Theme.of(context);
    final photos = e.count > 1 ? '${e.count} photos' : '1 photo';
    return ListTile(
      leading: Icon(
        ongoing ? Icons.fiber_manual_record : Icons.directions_walk,
        color: ongoing ? theme.colorScheme.error : null,
      ),
      title: Text('${shortDateSeconds(e.start)} → ${clockSeconds(e.end)}'),
      subtitle: Text(
        ongoing ? 'En cours · $photos' : '${duration(e.length.inSeconds)} · $photos',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => MotionEventScreen(link: widget.link, event: e)),
      ),
    );
  }
}

/// Photos d'un mouvement : une à la fois, en glissant ou avec le curseur.
class MotionEventScreen extends StatefulWidget {
  const MotionEventScreen({super.key, required this.link, required this.event});

  final SshLink link;
  final MotionEvent event;

  @override
  State<MotionEventScreen> createState() => _MotionEventScreenState();
}

class _MotionEventScreenState extends State<MotionEventScreen> {
  /// Photos gardées en mémoire (environ 100 à 200 Ko chacune).
  static const _cacheSize = 40;

  late final PageController _pages = PageController();
  final _cache = <String, Uint8List>{};
  final _pending = <String, Future<Uint8List>>{};
  int _index = 0;

  List<String> get _pictures => widget.event.pictures;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Charge une photo (une connexion SSH), une seule fois même si elle est
  /// demandée plusieurs fois en même temps.
  Future<Uint8List> _picture(String name) {
    final cached = _cache[name];
    if (cached != null) return Future.value(cached);
    return _pending[name] ??= _fetch(name).whenComplete(() => _pending.remove(name));
  }

  Future<Uint8List> _fetch(String name) async {
    final reply = Reply.parse(await widget.link.run(Cmd.motionPicture(widget.event.id, name)));
    if (!reply.ok) throw LinkError(capitalize(reply.message));
    final jpeg = motionJpegFrom(reply);
    _cache[name] = jpeg;
    while (_cache.length > _cacheSize) {
      _cache.remove(_cache.keys.first);
    }
    return jpeg;
  }

  void _onPage(int i) {
    setState(() => _index = i);
    // La suivante est préparée pendant qu'on regarde celle-ci.
    if (i + 1 < _pictures.length) unawaited(_picture(_pictures[i + 1]).then((_) {}, onError: (_) {}));
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    final n = _pictures.length;
    return Scaffold(
      appBar: AppBar(title: Text('Mouvement du ${shortDateSeconds(e.start)}')),
      backgroundColor: Colors.black,
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: n,
              onPageChanged: _onPage,
              itemBuilder: (context, i) => _PictureView(load: () => _picture(_pictures[i])),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${MotionEvent.pictureClock(_pictures[_index])} · ${_index + 1} / $n'
                    '${e.count > n ? ' (sur ${e.count} photos)' : ''}',
                    style: const TextStyle(color: Colors.white),
                  ),
                  if (n > 1)
                    Slider(
                      value: _index.toDouble(),
                      max: (n - 1).toDouble(),
                      divisions: n - 1,
                      onChanged: (v) => _pages.jumpToPage(v.round()),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Une photo : chargée à l'affichage, agrandissable avec deux doigts.
class _PictureView extends StatefulWidget {
  const _PictureView({required this.load});

  final Future<Uint8List> Function() load;

  @override
  State<_PictureView> createState() => _PictureViewState();
}

class _PictureViewState extends State<_PictureView> {
  late Future<Uint8List> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(errorText(snap.error!), style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => setState(() => _future = widget.load()),
                  child: const Text('Réessayer'),
                ),
              ],
            ),
          );
        }
        final jpeg = snap.data;
        if (jpeg == null) return const Center(child: CircularProgressIndicator());
        return InteractiveViewer(
          maxScale: 5,
          child: Center(child: Image.memory(jpeg, fit: BoxFit.contain, gaplessPlayback: true)),
        );
      },
    );
  }
}
