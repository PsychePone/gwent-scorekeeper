// Local Wi-Fi multiplayer with rooms and automatic reconnection.
//
// One player CREATES a game: their device becomes the host. It picks the
// rules, runs a small HTTP/WebSocket server and advertises a `_gwent._tcp`
// mDNS / Bonjour service. Other players JOIN: they browse the network for
// rooms, connect and send their profile (nickname, faction, leader). A
// browser can join too through a QR code: the host serves the guest page
// at `/`.
//
// When the host starts the game it owns the authoritative GameState,
// applies every action (its own and the guests') and broadcasts the full
// state after each change, so every device shows the same board.
//
// Connections drop when a phone sleeps or changes network. Nothing ends
// the game: a guest keeps retrying and rejoins its seat (`rejoin` with its
// device id), and the host keeps accepting rejoins for the whole game.
// Both sides persist enough to resume after the app itself was closed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:nsd/nsd.dart' as nsd;

import 'engine.dart';
import 'i18n.dart';
import 'ui/card_icons.dart';

const serviceType = '_gwent._tcp';
const protocolVersion = 2;

/// JSON message channel over a WebSocket.
class Conn {
  final WebSocket ws;
  final _ctrl = StreamController<Map<String, dynamic>>();
  final _done = Completer<void>();

  Conn(this.ws) {
    ws.pingInterval = const Duration(seconds: 3);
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

  static Future<Conn> connect(String host, int port) async =>
      Conn(await WebSocket.connect('ws://$host:$port').timeout(const Duration(seconds: 5)));

  void _finish() {
    if (!_done.isCompleted) _done.complete();
    _ctrl.close();
  }

  Stream<Map<String, dynamic>> get messages => _ctrl.stream;
  Future<void> get done => _done.future;
  bool get isOpen => !_done.isCompleted;

  void send(Map<String, dynamic> m) {
    if (isOpen) {
      try {
        ws.add(jsonEncode(m));
      } catch (_) {}
    }
  }

  Future<void> close() async {
    try {
      await ws.close();
    } catch (_) {}
    _finish();
  }
}

/// A player's profile as sent when joining.
class Profile {
  final String id;
  final String name;
  final String faction;
  final String? leader;
  final String leaderName;
  const Profile(this.id, this.name, this.faction, this.leader, this.leaderName);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'faction': faction, 'ld': leader, 'ldn': leaderName};

  factory Profile.fromJson(Map<String, dynamic> j) {
    final name = ((j['name'] ?? '') as String).trim();
    return Profile(
      (j['id'] ?? '') as String,
      name.isEmpty ? '?' : name,
      factionKeys.contains(j['faction']) ? j['faction'] as String : 'nr',
      j['ld'] as String?,
      (j['ldn'] ?? '') as String,
    );
  }

  Seat toSeat() => Seat(name, faction, leader: leader, leaderName: leaderName);
}

/// Players per network mode.
int maxPlayers(String mode) => switch (mode) { 'team' => 4, 'ffa' => 5, _ => 2 };
int minPlayers(String mode) => switch (mode) { 'team' => 4, 'ffa' => 3, _ => 2 };

/// This device's IPv4 address on the local network, or null.
Future<String?> localIp() async {
  try {
    final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    String? fallback;
    for (final i in ifs) {
      for (final a in i.addresses) {
        final ip = a.address;
        if (ip.startsWith('192.168.') || ip.startsWith('10.') || RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip)) {
          // Prefer Wi-Fi / hotspot interfaces over cellular or VPN ones.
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

// ---------------------------------------------------------------- browsing

/// A game found on the network.
class RoomInfo {
  final String id;
  final String hostName;
  final String mode;
  final String host;
  final int port;
  RoomInfo(this.id, this.hostName, this.mode, this.host, this.port);
}

/// Browses the network for rooms.
class RoomBrowser extends ChangeNotifier {
  final String myId;
  RoomBrowser(this.myId);

  nsd.Discovery? _disc;
  List<RoomInfo> rooms = [];
  String? error;

  Future<void> start() async {
    try {
      _disc = await nsd.startDiscovery(serviceType, ipLookupType: nsd.IpLookupType.v4);
      _disc!.addListener(_refresh);
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  void _refresh() {
    final list = <RoomInfo>[];
    for (final s in _disc?.services ?? <nsd.Service>[]) {
      final id = _txt(s.txt, 'id');
      if (id.isEmpty || id == myId || s.port == null) continue;
      final addr = (s.addresses ?? []).where((a) => a.type == InternetAddressType.IPv4).toList();
      final host = addr.isNotEmpty ? addr.first.address : (s.host ?? '');
      if (host.isEmpty || list.any((r) => r.id == id)) continue;
      final mode = _txt(s.txt, 'm');
      list.add(RoomInfo(id, _txt(s.txt, 'n'), modeKeys.contains(mode) ? mode : 'duel', host, s.port!));
    }
    list.sort((a, b) => a.hostName.toLowerCase().compareTo(b.hostName.toLowerCase()));
    rooms = list;
    notifyListeners();
  }

  Future<void> stop() async {
    try {
      if (_disc != null) await nsd.stopDiscovery(_disc!);
    } catch (_) {}
    _disc = null;
  }
}

// ---------------------------------------------------------------- joining

/// A guest's connection to a room until the game starts.
class JoinedRoom extends ChangeNotifier {
  final Conn conn;
  final StreamIterator<Map<String, dynamic>> it;
  final String host;
  final int port;
  final String myId;
  String mode = 'duel';
  List<Map<String, dynamic>> members = [];
  String? reason;

  /// Set when the game is already running and the host asks which seat is
  /// ours (see GameSession._reclaim); answer with [claim].
  List<Map<String, dynamic>>? claimSeats;

  JoinedRoom._(this.conn, this.it, this.host, this.port, this.myId);

  /// Connects and sends the profile. Throws when the host is unreachable.
  static Future<JoinedRoom> join(String host, int port, Profile me) async {
    final conn = await Conn.connect(host, port);
    final r = JoinedRoom._(conn, StreamIterator(conn.messages), host, port, me.id);
    conn.send({'t': 'hello', 'v': protocolVersion, 'cap': ['claim'], ...me.toJson()});
    return r;
  }

  void claim(int seat) {
    claimSeats = null;
    conn.send({'t': 'claim', 'seat': seat});
    notifyListeners();
  }

  /// Follows room updates until the game starts. Returns the session, or
  /// null if the room closed or refused ([reason] = full | started).
  Future<GameSession?> waitForStart() async {
    while (await it.moveNext()) {
      final m = it.current;
      switch (m['t']) {
        case 'room':
          mode = (m['mode'] ?? 'duel') as String;
          members = ((m['members'] ?? []) as List).cast<Map<String, dynamic>>();
          notifyListeners();
        case 'claim':
          claimSeats = ((m['seats'] ?? []) as List).cast<Map<String, dynamic>>();
          notifyListeners();
        case 'full':
        case 'started':
          reason = m['t'] as String;
          notifyListeners();
          await conn.close();
          return null;
        case 'start':
          final state = GameState.fromJson(m['s'] as Map<String, dynamic>);
          return GameSession.guest(
            state,
            conn,
            it,
            m['seat'] as int,
            GuestLink(host, port, myId),
          );
      }
    }
    notifyListeners();
    return null;
  }

  Future<void> leave() => conn.close();
}

/// Where a guest reconnects to.
class GuestLink {
  final String host;
  final int port;
  final String id;
  const GuestLink(this.host, this.port, this.id);
  Map<String, dynamic> toJson() => {'host': host, 'port': port, 'id': id};
  factory GuestLink.fromJson(Map<String, dynamic> j) => GuestLink(j['host'] as String, j['port'] as int, j['id'] as String);
}

// ---------------------------------------------------------------- hosting

class Member {
  final Profile profile;
  final Conn? conn;
  final StreamIterator<Map<String, dynamic>>? it;
  int team;
  Member(this.profile, this.conn, this.it, this.team);
  bool get isHost => conn == null;
  Map<String, dynamic> toJson() => {...profile.toJson(), 'team': team, 'host': isHost};
}

/// The host's room: accepts players until the game starts.
class RoomHost extends ChangeNotifier {
  final Profile me;
  final MatchRules rules;
  final String firstStarter; // random | me | opp
  late List<Member> members = [Member(me, null, null, 0)];
  HttpServer? _server;
  nsd.Registration? _reg;
  String? error;
  bool _started = false;

  RoomHost(this.me, this.rules, this.firstStarter);

  int get max => maxPlayers(rules.mode);
  int get min => minPlayers(rules.mode);
  int? get port => _server?.port;

  bool get canStart {
    if (members.length < min || members.length > max) return false;
    if (rules.mode == 'team') return members.where((m) => m.team == 0).length == 2;
    return true;
  }

  Future<void> start() async {
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _server!.listen(_onRequest, onError: (_) {});
      _reg = await advertise(me, rules.mode, _server!.port);
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  static Future<nsd.Registration> advertise(Profile me, String mode, int port) => nsd.register(nsd.Service(
        name: '${me.name.isEmpty ? 'Player' : me.name} ${me.id.substring(0, 4)}',
        type: serviceType,
        port: port,
        txt: {
          'id': utf8.encode(me.id),
          'n': utf8.encode(me.name),
          'm': utf8.encode(mode),
          'v': utf8.encode('$protocolVersion'),
        },
      ));

  /// After the start, requests (rejoins, the guest page) go to the game.
  GameSession? _session;

  Future<void> _onRequest(HttpRequest req) async {
    if (_session != null) {
      await _session!.handleRequest(req);
      return;
    }
    final conn = await acceptOrServe(req);
    if (conn == null) return;
    final it = StreamIterator(conn.messages);
    final ok = await it.moveNext().timeout(const Duration(seconds: 5), onTimeout: () => false);
    if (!ok || it.current['t'] != 'hello') {
      await conn.close();
      return;
    }
    if (_started) {
      conn.send({'t': 'started'});
      await conn.close();
      return;
    }
    if (members.length >= max) {
      conn.send({'t': 'full'});
      await conn.close();
      return;
    }
    final p = Profile.fromJson(it.current);
    members.removeWhere((m) => m.profile.id == p.id && !m.isHost);
    final teamA = members.where((m) => m.team == 0).length;
    final member = Member(p, conn, it, teamA <= members.length - teamA ? 0 : 1);
    members.add(member);
    _broadcastRoom();
    notifyListeners();
    // A player who leaves before the start is removed from the room.
    conn.done.then((_) {
      if (_started) return;
      members.remove(member);
      _broadcastRoom();
      notifyListeners();
    });
  }

  void _broadcastRoom() {
    final j = {
      't': 'room',
      'mode': rules.mode,
      'max': max,
      'members': [for (final m in members) m.toJson()],
    };
    for (final m in members) {
      m.conn?.send(j);
    }
  }

  void setTeam(Member m, int team) {
    m.team = team;
    _broadcastRoom();
    notifyListeners();
  }

  /// Starts the game: builds seats in turn order and hands every
  /// connection and the server to a host GameSession.
  GameSession startGame() {
    _started = true;
    final List<Member> order;
    if (rules.mode == 'team') {
      final a = members.where((m) => m.team == 0).toList();
      final b = members.where((m) => m.team == 1).toList();
      order = [a[0], b[0], a[1], b[1]];
    } else {
      order = [...members];
    }
    final hostSeat = order.indexWhere((m) => m.isHost);
    final rnd = Random();
    final starter = switch (firstStarter) {
      'me' => hostSeat,
      'opp' => (hostSeat + 1) % order.length,
      _ => rnd.nextInt(order.length),
    };
    final state = GameState.create([for (final m in order) m.profile.toSeat()], rules, starter: starter, rnd: rnd);
    final peers = <HostPeer>[
      for (var i = 0; i < order.length; i++)
        if (!order[i].isHost) HostPeer(order[i].profile.id, i, order[i].conn, order[i].it),
    ];
    for (final p in peers) {
      p.conn!.send({'t': 'start', 'seat': p.seat, 's': state.toJson()});
    }
    // The server keeps its single listener (this room), which forwards
    // every request to the session from now on.
    final session = GameSession.host(state, hostSeat, peers, _server!, _reg, me, rules.mode, listen: false);
    _session = session;
    _server = null;
    _reg = null;
    return session;
  }

  /// Closes the room without starting.
  Future<void> close() async {
    try {
      if (_reg != null) await nsd.unregister(_reg!);
    } catch (_) {}
    for (final m in members) {
      await m.conn?.close();
    }
    await _server?.close(force: true);
  }
}

String? _guestPage;

/// Serves the browser guest page for plain GET requests, upgrades
/// WebSocket requests and returns their connection.
Future<Conn?> acceptOrServe(HttpRequest req) async {
  if (WebSocketTransformer.isUpgradeRequest(req)) {
    return Conn(await WebSocketTransformer.upgrade(req));
  }
  // Card icon images (if bundled) for the browser guest: /icons/<key>.
  if (req.method == 'GET' && req.uri.path.startsWith('/icons/')) {
    final p = CardIcons.path(Uri.decodeComponent(req.uri.path.substring(7)));
    if (p != null) {
      final data = await rootBundle.load(p);
      final ext = p.split('.').last.toLowerCase();
      req.response
        ..headers.contentType = ContentType('image', ext == 'jpg' ? 'jpeg' : ext)
        ..headers.set('Cache-Control', 'max-age=86400')
        ..add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      await req.response.close();
      return null;
    }
  }
  // Table textures for the browser guest.
  if (req.method == 'GET' && req.uri.path.startsWith('/tex/')) {
    final name = req.uri.pathSegments.last;
    if (const {'table.webp', 'lane.webp'}.contains(name)) {
      final data = await rootBundle.load('assets/textures/$name');
      req.response
        ..headers.contentType = ContentType('image', 'webp')
        ..headers.set('Cache-Control', 'max-age=86400')
        ..add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      await req.response.close();
      return null;
    }
  }
  // The number font (if bundled) for the browser guest.
  if (req.method == 'GET' && req.uri.path == '/font' && CardFont.path != null) {
    final data = await rootBundle.load(CardFont.path!);
    req.response
      ..headers.contentType = ContentType('font', CardFont.path!.toLowerCase().endsWith('.otf') ? 'otf' : 'ttf')
      ..headers.set('Cache-Control', 'max-age=86400')
      ..add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    await req.response.close();
    return null;
  }
  if (req.method == 'GET' && (req.uri.path == '/' || req.uri.path == '/index.html')) {
    // The string table and leader list for the browser's language are
    // baked into the page.
    _guestPage ??= await rootBundle.loadString('assets/web/guest.html');
    final polish = (req.headers.value('accept-language') ?? '').toLowerCase().startsWith('pl');
    final ld = [
      for (final l in leaders) {'id': l.id, 'f': l.faction, 'name': l.name, 'kind': l.kind, 'arg': l.arg}
    ];
    final html = _guestPage!
        .replaceFirst('/*I18N*/{}', jsonEncode(stringsFor(polish)))
        .replaceFirst('/*LEADERS*/[]', jsonEncode(ld))
        .replaceFirst('/*ICONS*/[]', jsonEncode(CardIcons.all.keys.toList()));
    req.response
      ..headers.contentType = ContentType.html
      ..headers.set('Cache-Control', 'no-store')
      ..write(html);
    await req.response.close();
    return null;
  }
  req.response.statusCode = HttpStatus.notFound;
  await req.response.close();
  return null;
}

/// A guest seat as the host sees it. [conn] is null while disconnected.
class HostPeer {
  /// The device id; replaced when a player takes their seat back from
  /// another device or browser.
  String id;
  final int seat;
  Conn? conn;
  StreamIterator<Map<String, dynamic>>? it;
  HostPeer(this.id, this.seat, this.conn, this.it);
  bool get online => conn != null && conn!.isOpen;
}

// ---------------------------------------------------------------- session

enum SessionMode { local, host, guest }

/// One running game, local or networked.
class GameSession extends ChangeNotifier {
  final SessionMode mode;
  final int me;
  GameState state;
  final _undo = <(String, int)>[];
  final _rnd = Random();
  bool _closed = false;

  // host
  final List<HostPeer> peers;
  HttpServer? server;
  nsd.Registration? _reg;
  final Profile? hostProfile;
  final String? roomMode;

  // guest
  Conn? conn;
  final GuestLink? link;

  /// Guest: false while reconnecting. Host: always true.
  bool connected = true;
  Msg? error;
  int errorSeq = 0;

  GameSession.local(this.state)
      : mode = SessionMode.local,
        me = 0,
        peers = const [],
        link = null,
        hostProfile = null,
        roomMode = null;

  GameSession.host(this.state, this.me, this.peers, HttpServer this.server, this._reg, Profile this.hostProfile,
      String this.roomMode,
      {bool listen = true})
      : mode = SessionMode.host,
        link = null {
    if (listen) server!.listen(handleRequest, onError: (_) {});
    for (final p in peers) {
      _watchPeer(p);
    }
  }

  GameSession.guest(this.state, Conn this.conn, StreamIterator<Map<String, dynamic>> it, this.me, GuestLink this.link)
      : mode = SessionMode.guest,
        peers = const [],
        hostProfile = null,
        roomMode = null {
    _listenGuest(conn!, it);
  }

  bool get isNet => mode != SessionMode.local;

  /// Whether this device may add cards to [side].
  bool canEdit(int side) => !isNet || side == state.sideOf(me);

  /// Host: seats whose device is currently disconnected.
  List<int> get offlineSeats => [for (final p in peers) if (!p.online) p.seat];

  static Stream<Map<String, dynamic>> _drain(StreamIterator<Map<String, dynamic>> it) async* {
    while (await it.moveNext()) {
      yield it.current;
    }
  }

  // ----- host side

  void _watchPeer(HostPeer p) {
    final c = p.conn;
    final it = p.it;
    if (c == null || it == null) return;
    _drain(it).listen((m) {
      if (m['t'] == 'act') _hostApply(m['a'] as Map<String, dynamic>, p.seat, from: p);
    }, onDone: () {
      if (identical(p.conn, c)) {
        p.conn = null;
        if (!_closed) notifyListeners();
      }
    });
  }

  /// Accepts rejoins from guests and serves the guest page.
  Future<void> handleRequest(HttpRequest req) async {
    final c = await acceptOrServe(req);
    if (c == null) return;
    final it = StreamIterator(c.messages);
    final ok = await it.moveNext().timeout(const Duration(seconds: 5), onTimeout: () => false);
    if (!ok) {
      await c.close();
      return;
    }
    final m = it.current;
    final id = (m['id'] ?? '') as String;
    var peer = peers.where((p) => p.id == id).firstOrNull;
    // A device we don't know: the player may have come back from another
    // browser, a private tab, or with cleared storage. Give them their seat
    // back instead of locking them out of the game.
    if (peer == null && m['t'] == 'hello') peer = await _reclaim(m, c, it);
    if (peer == null) {
      c.send({'t': 'started'});
      await c.close();
      return;
    }
    peer.id = id;
    // Same device again (rejoin, or a fresh join after an app restart).
    await peer.conn?.close();
    peer
      ..conn = c
      ..it = it;
    _watchPeer(peer);
    c.send({'t': 'start', 'seat': peer.seat, 's': state.toJson()});
    notifyListeners();
  }

  /// Finds the seat a returning player belongs to: the one with their
  /// nickname, or else the one they pick from a list (guests that support
  /// it say so with cap: ['claim']). Seats whose player is still connected
  /// are offered too: an old connection can linger for a few seconds after
  /// a browser is closed.
  Future<HostPeer?> _reclaim(Map<String, dynamic> hello, Conn c, StreamIterator<Map<String, dynamic>> it) async {
    if (peers.isEmpty) return null;
    String norm(String v) => v.trim().toLowerCase();
    final name = norm('${hello['name'] ?? ''}');
    final byName = peers.where((p) => norm(state.seats[p.seat].name) == name).toList();
    if (name.isNotEmpty && byName.length == 1) return byName.first;
    if (!((hello['cap'] as List?)?.contains('claim') ?? false)) return null;
    final offer = [...peers]..sort((a, b) => (a.online ? 1 : 0) - (b.online ? 1 : 0));
    c.send({
      't': 'claim',
      'seats': [
        for (final p in offer)
          {'seat': p.seat, 'name': state.seats[p.seat].name, 'faction': state.seats[p.seat].faction, 'online': p.online}
      ],
    });
    final got = await it.moveNext().timeout(const Duration(minutes: 5), onTimeout: () => false);
    if (!got || it.current['t'] != 'claim') return null;
    final seat = it.current['seat'];
    return peers.where((p) => p.seat == seat).firstOrNull;
  }

  void _broadcast() {
    final j = {'t': 'state', 's': state.toJson()};
    for (final p in peers) {
      p.conn?.send(j);
    }
  }

  /// Everything needed to resume hosting after the app was closed.
  Map<String, dynamic> hostResumeInfo() => {
        'state': state.toJson(),
        'me': me,
        'port': server?.port,
        'peers': [for (final p in peers) {'id': p.id, 'seat': p.seat}],
        'profile': hostProfile!.toJson(),
        'mode': roomMode,
      };

  /// Restores a hosted game: binds the same port when possible and waits
  /// for the guests to reconnect.
  static Future<GameSession> resumeHost(Map<String, dynamic> j) async {
    final state = GameState.fromJson(j['state'] as Map<String, dynamic>);
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.anyIPv4, (j['port'] ?? 0) as int);
    } catch (_) {
      server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    final profile = Profile.fromJson(j['profile'] as Map<String, dynamic>);
    final mode = (j['mode'] ?? 'duel') as String;
    nsd.Registration? reg;
    try {
      reg = await RoomHost.advertise(profile, mode, server.port);
    } catch (_) {}
    final peers = [
      for (final p in (j['peers'] as List).cast<Map<String, dynamic>>()) HostPeer(p['id'] as String, p['seat'] as int, null, null)
    ];
    return GameSession.host(state, j['me'] as int, peers, server, reg, profile, mode);
  }

  // ----- guest side

  void _listenGuest(Conn c, StreamIterator<Map<String, dynamic>> it) {
    _drain(it).listen((m) {
      switch (m['t']) {
        case 'start':
        case 'state':
          state = GameState.fromJson(m['s'] as Map<String, dynamic>);
          connected = true;
          notifyListeners();
        case 'err':
          _fail((m['m'] as List).cast<String>());
        case 'started':
          // The host no longer knows this seat (new game hosted).
          _fail(['errSeatGone']);
      }
    }, onDone: () {
      if (_closed || !identical(conn, c)) return;
      connected = false;
      notifyListeners();
      _reconnectLoop();
    });
  }

  bool _reconnecting = false;

  /// Retries until the host answers. Also called when the app resumes.
  Future<void> reconnect() async {
    if (mode != SessionMode.guest || _closed) return;
    if (connected && conn != null && conn!.isOpen) return;
    await _reconnectLoop();
  }

  Future<void> _reconnectLoop() async {
    if (_reconnecting) return;
    _reconnecting = true;
    while (!_closed && !(conn?.isOpen ?? false)) {
      try {
        final c = await Conn.connect(link!.host, link!.port);
        final it = StreamIterator(c.messages);
        conn = c;
        c.send({'t': 'rejoin', 'v': protocolVersion, 'id': link!.id, 'seat': me});
        _listenGuest(c, it);
        break;
      } catch (_) {
        await Future.delayed(const Duration(seconds: 2));
      }
    }
    _reconnecting = false;
  }

  /// Resumes a guest game after the app was closed.
  static Future<GameSession> resumeGuest(Map<String, dynamic> j) async {
    final link = GuestLink.fromJson(j['link'] as Map<String, dynamic>);
    final state = GameState.fromJson(j['state'] as Map<String, dynamic>);
    final c = await Conn.connect(link.host, link.port);
    final it = StreamIterator(c.messages);
    c.send({'t': 'rejoin', 'v': protocolVersion, 'id': link.id, 'seat': j['me']});
    return GameSession.guest(state, c, it, j['me'] as int, link);
  }

  Map<String, dynamic> guestResumeInfo() => {'state': state.toJson(), 'me': me, 'link': link!.toJson()};

  // ----- actions

  void _fail(Msg m) {
    error = m;
    errorSeq++;
    notifyListeners();
  }

  /// Performs an action. In local mode [actor] is the seat the action is
  /// made for; in network games it is always this device's player.
  void act(Map<String, dynamic> a, {int? actor}) {
    switch (mode) {
      case SessionMode.local:
        _hostApply(a, actor ?? state.turn);
      case SessionMode.host:
        _hostApply(a, me);
      case SessionMode.guest:
        if (conn == null || !conn!.isOpen) {
          _fail(['errOffline']);
          reconnect();
          return;
        }
        conn!.send({'t': 'act', 'a': a});
    }
  }

  void _hostApply(Map<String, dynamic> a, int actor, {HostPeer? from}) {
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
      if (from != null) {
        from.conn?.send({'t': 'err', 'm': err});
      } else {
        _fail(err);
      }
      return;
    }
    notifyListeners();
    _broadcast();
  }

  /// Leaves the game for good (the user chose to).
  Future<void> leave() async {
    _closed = true;
    await conn?.close();
    for (final p in peers) {
      await p.conn?.close();
    }
    try {
      if (_reg != null) await nsd.unregister(_reg!);
    } catch (_) {}
    await server?.close(force: true);
  }
}
