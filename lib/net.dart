// Local Wi-Fi multiplayer.
//
// Discovery: every device in the lobby advertises a `_gwent._tcp` mDNS /
// Bonjour service and browses for others. No internet or server needed.
//
// Transport: each lobby device runs a small WebSocket server. The player who
// sends an invite connects to the invitee's server. The invitee becomes the
// HOST: it owns the authoritative GameState, applies every action (its own
// and the guest's) and broadcasts the full state after each change. Both
// devices therefore always show exactly the same board and score.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:nsd/nsd.dart' as nsd;

import 'engine.dart';
import 'i18n.dart';

const serviceType = '_gwent._tcp';
const protocolVersion = 1;

/// JSON message channel over a WebSocket. Messages are buffered until the
/// first listener attaches, so nothing is lost while screens change.
class Conn {
  final WebSocket ws;
  final _ctrl = StreamController<Map<String, dynamic>>();
  final _done = Completer<void>();

  Conn(this.ws) {
    ws.pingInterval = const Duration(seconds: 4);
    ws.listen(
      (data) {
        try {
          _ctrl.add(jsonDecode(data as String) as Map<String, dynamic>);
        } catch (_) {}
      },
      onDone: _finish,
      onError: (_) => _finish(),
      cancelOnError: true,
    );
  }

  void _finish() {
    if (!_done.isCompleted) _done.complete();
    _ctrl.close();
  }

  Stream<Map<String, dynamic>> get messages => _ctrl.stream;
  Future<void> get done => _done.future;
  bool get isOpen => !_done.isCompleted;

  void send(Map<String, dynamic> m) {
    if (isOpen) ws.add(jsonEncode(m));
  }

  Future<void> close() async {
    try {
      await ws.close();
    } catch (_) {}
    _finish();
  }
}

class Peer {
  final String id;
  final String name;
  final String faction;
  final String host;
  final int port;
  Peer(this.id, this.name, this.faction, this.host, this.port);
}

/// An invite received by this device.
class Invite {
  final Conn conn;
  final StreamIterator<Map<String, dynamic>> it;
  final Map<String, dynamic> hello;
  Invite(this.conn, this.it, this.hello);

  String get name => (hello['name'] ?? '?') as String;
  String get faction => (hello['faction'] ?? 'nr') as String;
  MatchRules get rules => MatchRules.fromJson((hello['rules'] ?? {}) as Map<String, dynamic>);
  String get first => (hello['first'] ?? 'random') as String;

  /// True when the guest plays in a browser (QR join) instead of the app.
  bool get web => hello['web'] == true;
}

/// This device's IPv4 address on the local network, or null.
Future<String?> localIp() async {
  try {
    final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    String? fallback;
    for (final i in ifs) {
      for (final a in i.addresses) {
        final ip = a.address;
        if (ip.startsWith('192.168.') || ip.startsWith('10.') || RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip)) {
          // Prefer Wi-Fi interfaces over cellular/VPN ones.
          if (i.name.startsWith('wlan') || i.name.startsWith('en') || i.name.startsWith('ap')) return ip;
          fallback ??= ip;
        }
      }
    }
    return fallback;
  } catch (_) {
    return null;
  }
}

String _txt(Map<String, Uint8List?>? txt, String k) {
  final v = txt?[k];
  return v == null ? '' : utf8.decode(v, allowMalformed: true);
}

class Lobby extends ChangeNotifier {
  final String myId;
  final String myName;
  final String myFaction;
  Lobby(this.myId, this.myName, this.myFaction);

  HttpServer? _server;
  nsd.Registration? _reg;
  nsd.Discovery? _disc;
  List<Peer> peers = [];
  String? error;
  bool busy = false;

  /// Called when another device invites us.
  void Function(Invite invite)? onInvite;

  Future<void> start() async {
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _server!.listen(_onRequest, onError: (_) {});
      final shortId = myId.substring(0, 4);
      _reg = await nsd.register(nsd.Service(
        name: '${myName.isEmpty ? 'Player' : myName} $shortId',
        type: serviceType,
        port: _server!.port,
        txt: {
          'id': utf8.encode(myId),
          'n': utf8.encode(myName),
          'f': utf8.encode(myFaction),
          'v': utf8.encode('$protocolVersion'),
        },
      ));
      _disc = await nsd.startDiscovery(serviceType, ipLookupType: nsd.IpLookupType.v4);
      _disc!.addListener(_refresh);
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  void _refresh() {
    final list = <Peer>[];
    for (final s in _disc?.services ?? <nsd.Service>[]) {
      final id = _txt(s.txt, 'id');
      if (id.isEmpty || id == myId || s.port == null) continue;
      final addr = (s.addresses ?? []).where((a) => a.type == InternetAddressType.IPv4).toList();
      final host = addr.isNotEmpty ? addr.first.address : (s.host ?? '');
      if (host.isEmpty) continue;
      if (list.any((p) => p.id == id)) continue;
      list.add(Peer(id, _txt(s.txt, 'n'), _txt(s.txt, 'f'), host, s.port!));
    }
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    peers = list;
    notifyListeners();
  }

  /// Port of the lobby server, for the browser-join QR code.
  int? get port => _server?.port;

  static String? _guestPage;

  /// Serves the browser guest client with the string table for the
  /// browser's language baked in.
  Future<void> _serveGuestPage(HttpRequest req) async {
    _guestPage ??= await rootBundle.loadString('assets/web/guest.html');
    final polish = (req.headers.value('accept-language') ?? '').toLowerCase().startsWith('pl');
    final html = _guestPage!.replaceFirst('/*I18N*/{}', jsonEncode(stringsFor(polish)));
    req.response
      ..headers.contentType = ContentType.html
      ..headers.set('Cache-Control', 'no-store')
      ..write(html);
    await req.response.close();
  }

  Future<void> _onRequest(HttpRequest req) async {
    if (!WebSocketTransformer.isUpgradeRequest(req)) {
      if (req.method == 'GET' && (req.uri.path == '/' || req.uri.path == '/index.html')) {
        await _serveGuestPage(req);
        return;
      }
      req.response
        ..statusCode = HttpStatus.notFound
        ..close();
      return;
    }
    final conn = Conn(await WebSocketTransformer.upgrade(req));
    final it = StreamIterator(conn.messages);
    final ok = await it.moveNext().timeout(const Duration(seconds: 5), onTimeout: () => false);
    if (!ok || it.current['t'] != 'hello') {
      await conn.close();
      return;
    }
    if (busy || onInvite == null) {
      conn.send({'t': 'busy'});
      await conn.close();
      return;
    }
    busy = true;
    onInvite!(Invite(conn, it, it.current));
  }

  /// Hands the running server over to a host GameSession.
  HttpServer? takeServer() {
    final s = _server;
    _server = null;
    return s;
  }

  Future<void> stop() async {
    onInvite = null;
    try {
      if (_disc != null) await nsd.stopDiscovery(_disc!);
    } catch (_) {}
    try {
      if (_reg != null) await nsd.unregister(_reg!);
    } catch (_) {}
    _disc = null;
    _reg = null;
    await _server?.close(force: true);
    _server = null;
  }
}

enum SessionMode { local, host, guest }

/// One running game, local or networked.
class GameSession extends ChangeNotifier {
  final SessionMode mode;
  final int me;
  GameState state;
  final Conn? conn;
  final HttpServer? server;
  final _undo = <(String, int)>[];
  final _rnd = Random();
  StreamSubscription? _sub;

  bool connected = true;
  Msg? error;
  int errorSeq = 0;

  GameSession.local(this.state)
      : mode = SessionMode.local,
        me = 0,
        conn = null,
        server = null;

  GameSession.host(this.state, this.conn, this.server, StreamIterator<Map<String, dynamic>> it)
      : mode = SessionMode.host,
        me = 0 {
    _listen(_drain(it));
    _broadcast();
  }

  GameSession.guest(this.state, this.conn, StreamIterator<Map<String, dynamic>> it)
      : mode = SessionMode.guest,
        me = 1,
        server = null {
    _listen(_drain(it));
  }

  bool get isNet => mode != SessionMode.local;

  /// Whether this device may change cards on [side].
  bool canEdit(int side) => !isNet || side == state.sideOf(me);

  static Stream<Map<String, dynamic>> _drain(StreamIterator<Map<String, dynamic>> it) async* {
    while (await it.moveNext()) {
      yield it.current;
    }
  }

  void _listen(Stream<Map<String, dynamic>> s) {
    _sub = s.listen(_onMessage, onDone: () {
      if (connected) {
        connected = false;
        notifyListeners();
      }
    });
  }

  void _onMessage(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'state':
        state = GameState.fromJson(m['s'] as Map<String, dynamic>);
        notifyListeners();
      case 'act':
        if (mode == SessionMode.host) _hostApply(m['a'] as Map<String, dynamic>, 1);
      case 'err':
        _fail((m['m'] as List).cast<String>());
      case 'bye':
        connected = false;
        notifyListeners();
    }
  }

  void _fail(Msg m) {
    error = m;
    errorSeq++;
    notifyListeners();
  }

  void _broadcast() => conn?.send({'t': 'state', 's': state.toJson()});

  /// Performs an action. In local mode [actor] is the side the action is
  /// made for; in network games it is always this device's player.
  void act(Map<String, dynamic> a, {int? actor}) {
    switch (mode) {
      case SessionMode.local:
        _hostApply(a, actor ?? state.turn);
      case SessionMode.host:
        _hostApply(a, me);
      case SessionMode.guest:
        conn?.send({'t': 'act', 'a': a});
    }
  }

  void _hostApply(Map<String, dynamic> a, int actor) {
    Msg? err;
    if (a['type'] == 'undo') {
      if (_undo.isEmpty) {
        err = ['nothingUndo'];
      } else if (isNet && _undo.last.$2 != actor) {
        err = ['cantUndo'];
      } else {
        final seq = state.msgSeq;
        state = GameState.decode(_undo.removeLast().$1)
          ..msg = [
            ['undone']
          ]
          ..msgSeq = seq + 1;
      }
    } else {
      final before = state.encode();
      err = state.apply(a, actor, strict: isNet, rnd: _rnd);
      if (err == null) {
        _undo.add((before, actor));
        if (_undo.length > 60) _undo.removeAt(0);
      }
    }
    if (err != null) {
      if (actor == me || !isNet) {
        _fail(err);
      } else {
        conn?.send({'t': 'err', 'm': err});
      }
      return;
    }
    notifyListeners();
    _broadcast();
  }

  Future<void> leave() async {
    conn?.send({'t': 'bye'});
    await _sub?.cancel();
    await conn?.close();
    await server?.close(force: true);
  }
}
