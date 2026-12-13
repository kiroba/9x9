// 9x9: First Rooms — alpha game logic.
//
// The maze, shells, keycards and locked doors come from the
// nine_by_nine_maze engine in The-Omniverse (dependency, not copied).
// This file is the alpha shell's logic: continuous movement inside the
// engine's rooms, shards, health, and the four prologue enemies.
//
// Enemy behaviour is adapted from the proven First Rooms core
// (Extra / Usher / Fetch / Double). ENEMIES NEVER HAVE HALOS — the
// player is an Echo; no halo is the tell, especially for Fetch and
// the Double. The renderer must not draw one on any enemy.

import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';

enum EnemyKind { extra, usher, fetch, doubleEnemy }

enum GamePhase { menu, playing, won, lost }

class Enemy {
  Enemy(this.kind, this.x, this.y, this.z, this.hp)
    : homeX = x,
      homeY = y,
      homeZ = z,
      maxHp = hp;

  final EnemyKind kind;
  double x;
  double y;
  int z;
  final double homeX;
  final double homeY;
  final int homeZ;
  int hp;
  final int maxHp;
  String state = 'idle';
  double timer = 0;
  double cooldown = 0;
  double flash = 0;
  double lungeX = 0;
  double lungeY = 0;
  bool awake = true;
  bool melted = false;
  bool swapUsed = false;
  double swapTimer = -1;
  List<Vec3> carryPath = const [];
  int carryIdx = 0;

  bool get alive => hp > 0;
  Vec3 get cell => Vec3(x.floor(), y.floor(), z);
}

class Pickup {
  Pickup(this.cell, this.kind);
  final Vec3 cell;
  final String kind; // 'shard' or 'heal'
  bool taken = false;
}

class Game {
  Game() {
    _build();
  }

  static const int shardsToWin = 5;
  static const double playerSpeed = 2.6; // rooms per second
  static const double radius = 0.18;

  late Maze maze;
  late KeycardEngine keycards;
  late List<Enemy> enemies;
  late List<Pickup> pickups;

  GamePhase phase = GamePhase.menu;
  double px = 0.5;
  double py = 0.5;
  int pz = 0;
  double angle = 0; // radians; 0 = east, -pi/2 = north
  double health = 100;
  int shards = 0;
  double elapsed = 0;
  String cue = '';
  String notice = '';
  double noticeTimer = 0;
  double fetchProximity = 0;
  double strikeFlash = 0;
  bool grabbed = false;
  double breakFree = 0;
  bool doubleDefeated = false;

  double _strikeCooldown = 0;
  bool _prevStrike = false;
  double _lockedCueCooldown = 0;
  final Set<Vec3> _visited = {};

  Vec3 get playerCell => Vec3(px.floor(), py.floor(), pz);
  MazeRoom? get playerRoom => maze.roomAt(playerCell);
  bool get shardsComplete => shards >= shardsToWin;
  bool get exitUnlocked => shardsComplete && doubleDefeated;
  Enemy get doubleEnemy =>
      enemies.firstWhere((e) => e.kind == EnemyKind.doubleEnemy);
  int? get bossHp =>
      doubleEnemy.awake && doubleEnemy.alive ? doubleEnemy.hp : null;
  Set<Vec3> get visited => _visited;

  bool get canGoUp => playerRoom?.doors.contains(Direction.up) ?? false;
  bool get canGoDown => playerRoom?.doors.contains(Direction.down) ?? false;

  void _build() {
    maze = MazeGenerator().generate(band: DifficultyBand.novice);
    keycards = KeycardEngine(maze: maze);
    final spawn = maze.corners.first.position;
    px = spawn.x + 0.5;
    py = spawn.y + 0.5;
    pz = spawn.z;
    angle = spawn.y > 6 ? -pi / 2 : pi / 2;
    health = 100;
    shards = 0;
    elapsed = 0;
    cue = '';
    notice = '';
    grabbed = false;
    breakFree = 0;
    doubleDefeated = false;
    _visited
      ..clear()
      ..add(playerCell);

    final dist = _distances(spawn);
    final maxDist = dist.values.fold(0, max);
    final used = <Vec3>{spawn, maze.exitRoom.position};

    Vec3 pick(double fraction, {bool avoidHeart = true}) {
      final target = max(2, (maxDist * fraction).round());
      final rooms =
          maze.rooms
              .where(
                (r) =>
                    !used.contains(r.position) &&
                    dist.containsKey(r.position) &&
                    (!avoidHeart || !r.isHeart),
              )
              .toList()
            ..sort((a, b) {
              final da =
                  (dist[a.position]! - target).abs() + (a.isHazard ? 2 : 0);
              final db =
                  (dist[b.position]! - target).abs() + (b.isHazard ? 2 : 0);
              return da.compareTo(db);
            });
      final room = rooms.first.position;
      used.add(room);
      return room;
    }

    Enemy make(EnemyKind kind, Vec3 cell, int hp) =>
        Enemy(kind, cell.x + 0.5, cell.y + 0.5, cell.z, hp);

    final extra = make(EnemyKind.extra, pick(0.22), 1);
    final usher = make(EnemyKind.usher, pick(0.48), 3);
    final fetch = make(EnemyKind.fetch, pick(0.74), 3);
    final dbl = make(EnemyKind.doubleEnemy, maze.exitRoom.position, 6)
      ..awake = false
      ..state = 'dormant';
    enemies = [extra, usher, fetch, dbl];

    pickups = [
      for (final f in [0.18, 0.38, 0.58, 0.78, 0.92]) Pickup(pick(f), 'shard'),
      for (final f in [0.3, 0.55, 0.8]) Pickup(pick(f), 'heal'),
    ];
  }

  void start() {
    if (phase == GamePhase.menu) phase = GamePhase.playing;
  }

  void restart() {
    _build();
    phase = GamePhase.playing;
  }

  /// BFS distances through doors (locked doors count: keys exist).
  Map<Vec3, int> _distances(Vec3 from) {
    final dist = <Vec3, int>{from: 0};
    final queue = <Vec3>[from];
    while (queue.isNotEmpty) {
      final cur = queue.removeAt(0);
      final room = maze.roomAt(cur);
      if (room == null) continue;
      for (final d in room.doors) {
        final next = cur + d.offset;
        if (!dist.containsKey(next) && maze.roomAt(next) != null) {
          dist[next] = dist[cur]! + 1;
          queue.add(next);
        }
      }
    }
    return dist;
  }

  /// Next room on a shortest door path from [from] to [to], or null.
  /// Enemies obey locked doors: a still-locked door is a wall to them.
  Vec3? _nextStep(Vec3 from, Vec3 to) {
    if (from == to) return null;
    final prev = <Vec3, Vec3>{};
    final seen = <Vec3>{from};
    final queue = <Vec3>[from];
    while (queue.isNotEmpty) {
      final cur = queue.removeAt(0);
      final room = maze.roomAt(cur);
      if (room == null) continue;
      for (final d in room.doors) {
        if (keycards.doorKeyBand(cur, d) != null) continue;
        final next = cur + d.offset;
        if (seen.contains(next) || maze.roomAt(next) == null) continue;
        seen.add(next);
        prev[next] = cur;
        if (next == to) {
          var step = next;
          while (prev[step] != from) {
            step = prev[step]!;
          }
          return step;
        }
        queue.add(next);
      }
    }
    return null;
  }

  bool _reachable(Vec3 from, Vec3 to) =>
      from == to || _nextStep(from, to) != null;

  void goVertical(bool up) {
    if (phase != GamePhase.playing || grabbed) return;
    final dir = up ? Direction.up : Direction.down;
    final room = playerRoom;
    if (room == null || !room.doors.contains(dir)) return;
    final band = keycards.doorKeyBand(playerCell, dir);
    if (band != null) {
      _tryScan(dir, band);
      if (keycards.doorKeyBand(playerCell, dir) != null) return;
    }
    pz += up ? 1 : -1;
    _visited.add(playerCell);
    _say(up ? 'You climb a layer.' : 'You descend a layer.');
  }

  void _say(String text) {
    notice = text;
    noticeTimer = 3;
  }

  bool _tryScan(Direction dir, KeyBand band) {
    if (keycards.carriedCount(band) <= 0) {
      if (_lockedCueCooldown <= 0) {
        _lockedCueCooldown = 3;
        _say('Locked. Needs a ${band.name} keycard.');
      }
      return false;
    }
    final result = keycards.scanDoor(playerCell, dir, band);
    if (result == ScanResult.opened) {
      _say('${band.name} keycard consumed. Door open.');
      return true;
    }
    return false;
  }

  /// [moveX]/[moveY]: analogue input, moveY -1 = forward.
  /// [turnRate]: radians per second from drag / keys.
  void update(
    double dt, {
    required double moveX,
    required double moveY,
    required double turnRate,
    required bool strike,
  }) {
    if (phase != GamePhase.playing) return;
    dt = min(dt, 0.05);
    elapsed += dt;
    noticeTimer = max(0, noticeTimer - dt);
    if (noticeTimer == 0) notice = '';
    _lockedCueCooldown = max(0, _lockedCueCooldown - dt);
    _strikeCooldown = max(0, _strikeCooldown - dt);
    strikeFlash = max(0, strikeFlash - dt);

    angle += turnRate * dt;

    var mx = moveX;
    var my = moveY;
    final len = sqrt(mx * mx + my * my);
    if (len > 1) {
      mx /= len;
      my /= len;
    }
    final sinA = sin(angle);
    final cosA = cos(angle);
    final velX = (cosA * -my - sinA * mx) * playerSpeed;
    final velY = (sinA * -my + cosA * mx) * playerSpeed;
    if (len > 0 && !grabbed) {
      _movePlayer(velX * dt, velY * dt);
    }
    _visited.add(playerCell);

    final strikePressed = strike && !_prevStrike;
    _prevStrike = strike;
    if (strikePressed) _tryStrike();

    for (final e in enemies) {
      if (!e.alive) continue;
      e.cooldown = max(0, e.cooldown - dt);
      e.flash = max(0, e.flash - dt);
      switch (e.kind) {
        case EnemyKind.extra:
          _updateExtra(e, dt, velX, velY);
        case EnemyKind.usher:
          _updateUsher(e, dt, min(1, len));
        case EnemyKind.fetch:
          _updateFetch(e, dt);
        case EnemyKind.doubleEnemy:
          _updateDouble(e, dt);
      }
    }

    final fetch = enemies.firstWhere((e) => e.kind == EnemyKind.fetch);
    final fd = _dist(fetch.x, fetch.y, px, py);
    fetchProximity =
        fetch.alive && fetch.z == pz && _reachable(fetch.cell, playerCell)
        ? (1 - (fd - 1.1) / 2.1).clamp(0, 1).toDouble()
        : 0;
    cue = _computeCue();

    _roomEffects(dt);

    if (health <= 0) {
      health = 0;
      phase = GamePhase.lost;
    } else if (playerCell == maze.exitRoom.position && exitUnlocked) {
      phase = GamePhase.won;
    }
  }

  void _roomEffects(double dt) {
    final room = playerRoom;
    if (room == null) return;
    if (room.isHazard) health -= 6 * dt;

    for (final p in pickups) {
      if (p.taken || p.cell != playerCell) continue;
      p.taken = true;
      if (p.kind == 'shard') {
        shards += 1;
        _say(
          shardsComplete
              ? 'All 5 shards. The heart is waiting.'
              : 'Shard $shards of $shardsToWin.',
        );
      } else {
        health = min(100, health + 30);
        _say('You recover. +30 health.');
      }
    }

    // Keycards lying here are picked up (engine placement).
    for (final band in keycards.keycardsInRoom(playerCell)) {
      final card = keycards.takeKeycard(playerCell, band);
      if (card != null) _say('Picked up a ${band.name} keycard.');
    }
  }

  // --- movement -------------------------------------------------------

  bool _doorPassable(Vec3 from, Direction dir, {bool isPlayer = false}) {
    final room = maze.roomAt(from);
    if (room == null || !room.doors.contains(dir)) return false;
    if (maze.roomAt(from + dir.offset) == null) return false;
    final band = keycards.doorKeyBand(from, dir);
    if (band == null) return true;
    if (isPlayer) return _tryScan(dir, band);
    return false;
  }

  /// Axis-separated move for an actor on layer [z]. Returns new x/y.
  (double, double) _moveActor(
    double x,
    double y,
    int z,
    double dx,
    double dy, {
    bool isPlayer = false,
  }) {
    var nx = x + dx;
    var ny = y;
    if (!_hitsWall(nx, ny, z, isPlayer: isPlayer)) {
      // keep nx
    } else {
      nx = x;
    }
    ny = y + dy;
    if (_hitsWall(nx, ny, z, isPlayer: isPlayer)) ny = y;
    return (nx, ny);
  }

  bool _hitsWall(double x, double y, int z, {bool isPlayer = false}) {
    final cx = x.floor();
    final cy = y.floor();
    final cell = Vec3(cx, cy, z);
    if (maze.roomAt(cell) == null) return true;
    // Near a wall with no passable door, the radius blocks.
    final fx = x - cx;
    final fy = y - cy;
    if (fx < radius &&
        !_doorPassable(cell, Direction.west, isPlayer: isPlayer)) {
      return true;
    }
    if (fx > 1 - radius &&
        !_doorPassable(cell, Direction.east, isPlayer: isPlayer)) {
      return true;
    }
    if (fy < radius &&
        !_doorPassable(cell, Direction.south, isPlayer: isPlayer)) {
      return true;
    }
    if (fy > 1 - radius &&
        !_doorPassable(cell, Direction.north, isPlayer: isPlayer)) {
      return true;
    }
    return false;
  }

  void _movePlayer(double dx, double dy) {
    final (nx, ny) = _moveActor(px, py, pz, dx, dy, isPlayer: true);
    px = nx;
    py = ny;
  }

  void _moveEnemy(Enemy e, double dx, double dy) {
    final (nx, ny) = _moveActor(e.x, e.y, e.z, dx, dy);
    e.x = nx;
    e.y = ny;
  }

  double _dist(double ax, double ay, double bx, double by) =>
      sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by));

  /// Walk toward a point, pathing room-centre to room-centre through
  /// doors (and changing layer at a vertical door).
  void _moveToward(
    Enemy e,
    double tx,
    double ty,
    int tz,
    double speed,
    double dt,
  ) {
    final targetCell = Vec3(tx.floor(), ty.floor(), tz);
    double wx = tx;
    double wy = ty;
    if (e.cell != targetCell) {
      final next = _nextStep(e.cell, targetCell);
      if (next == null) return;
      if (next.z != e.z) {
        // Head to our centre, then take the vertical door.
        if (_dist(e.x, e.y, e.cell.x + 0.5, e.cell.y + 0.5) < 0.12) {
          e.z = next.z;
          return;
        }
        wx = e.cell.x + 0.5;
        wy = e.cell.y + 0.5;
      } else if (_dist(e.x, e.y, e.cell.x + 0.5, e.cell.y + 0.5) > 0.38) {
        wx = e.cell.x + 0.5;
        wy = e.cell.y + 0.5;
      } else {
        wx = next.x + 0.5;
        wy = next.y + 0.5;
      }
    }
    final d = _dist(e.x, e.y, wx, wy);
    if (d < 0.02) return;
    final step = min(d, speed * dt);
    _moveEnemy(e, (wx - e.x) / d * step, (wy - e.y) / d * step);
  }

  void _damage(double amount) => health -= amount;

  void _knockPlayer(double dx, double dy) => _movePlayer(dx, dy);

  // --- Strike ---------------------------------------------------------

  void _tryStrike() {
    if (_strikeCooldown > 0) return;
    _strikeCooldown = 0.45;
    strikeFlash = 0.22;
    if (grabbed) {
      breakFree += 0.25;
      return;
    }
    Enemy? best;
    var bestD = double.infinity;
    for (final e in enemies) {
      if (!e.alive || e.z != pz) continue;
      final d = _dist(e.x, e.y, px, py);
      if (d > 1.75 || d >= bestD) continue;
      final facing =
          d < 0.8 ||
          ((e.x - px) * cos(angle) + (e.y - py) * sin(angle)) / d > 0.2;
      if (!facing) continue;
      best = e;
      bestD = d;
    }
    if (best == null) return;
    final e = best;
    e.hp -= 1;
    e.flash = 0.18;
    e.awake = true;
    final d = max(0.01, bestD);
    final knock = e.kind == EnemyKind.doubleEnemy ? 0.12 : 0.35;
    _moveEnemy(e, (e.x - px) / d * knock, (e.y - py) / d * knock);

    if (e.kind == EnemyKind.fetch && e.state == 'windup') {
      e.state = 'retreat';
      e.timer = 1.0;
      e.cooldown = 2.0;
    }
    if (e.kind == EnemyKind.doubleEnemy && e.state == 'swap-telegraph') {
      e.swapUsed = true;
      e.state = 'stunned';
      e.timer = 1.2;
      _say('Swap interrupted!');
    }

    if (!e.alive) {
      if (e.kind == EnemyKind.usher && grabbed) {
        grabbed = false;
        breakFree = 0;
        px = e.x;
        py = e.y;
        pz = e.z;
      }
      if (e.kind == EnemyKind.doubleEnemy) {
        doubleDefeated = true;
        _say(
          exitUnlocked
              ? 'The Double is gone. The exit is open.'
              : 'The Double is gone. Gather your shards.',
        );
      } else {
        _say('${_kindName(e.kind)} defeated.');
      }
    } else if (e.kind == EnemyKind.doubleEnemy &&
        !e.melted &&
        e.hp <= e.maxHp / 2) {
      e.melted = true;
      e.state = 'melt';
      e.timer = 1.0;
      e.swapTimer = 3.5;
      _say('It melts into your shape. No halo.');
    }
  }

  String _kindName(EnemyKind kind) => switch (kind) {
    EnemyKind.extra => 'The Extra',
    EnemyKind.usher => 'The Usher',
    EnemyKind.fetch => 'Fetch',
    EnemyKind.doubleEnemy => 'The Double',
  };

  // --- the Extra (beginner): wrongness --------------------------------

  void _updateExtra(Enemy e, double dt, double velX, double velY) {
    final pd = e.z == pz ? _dist(e.x, e.y, px, py) : double.infinity;
    if (e.state == 'mislead') {
      e.timer -= dt;
      _moveToward(e, e.lungeX, e.lungeY, e.z, 2.0, dt);
      if (e.timer <= 0) e.state = 'idle';
      return;
    }
    if (pd > 5 || _dist(e.x, e.y, e.homeX, e.homeY) > 2.6 || e.z != e.homeZ) {
      _moveToward(e, e.homeX, e.homeY, e.homeZ, 1.6, dt);
      return;
    }
    if (pd < 0.9 && e.cooldown <= 0) {
      final hazards =
          maze.rooms.where((r) => r.isHazard && r.position.z == e.z).toList()
            ..sort(
              (a, b) => _dist(a.position.x + 0.5, a.position.y + 0.5, e.x, e.y)
                  .compareTo(
                    _dist(b.position.x + 0.5, b.position.y + 0.5, e.x, e.y),
                  ),
            );
      final target = hazards.isEmpty ? null : hazards.first.position;
      e.lungeX = target == null ? e.homeX : target.x + 0.5;
      e.lungeY = target == null ? e.homeY : target.y + 0.5;
      e.state = 'mislead';
      e.timer = 1.4;
      e.cooldown = 4;
      return;
    }
    // Mirrored movement: whatever you do, it does the opposite.
    _moveEnemy(e, -velX * 0.92 * dt, -velY * 0.92 * dt);
  }

  // --- the Usher (intermediate): being taken --------------------------

  void _updateUsher(Enemy e, double dt, double inputMag) {
    final pd = e.z == pz ? _dist(e.x, e.y, px, py) : double.infinity;
    e.timer -= dt;
    switch (e.state) {
      case 'idle':
        if (pd < 4.5) {
          e.state = 'drift';
        } else {
          _moveToward(e, e.homeX, e.homeY, e.homeZ, 0.8, dt);
        }
      case 'drift':
        if (pd > 6) {
          e.state = 'idle';
        } else if (pd < 1.7 && e.cooldown <= 0) {
          e.state = 'telegraph';
          e.timer = 0.55;
        } else if (pd > 1.45) {
          _moveToward(e, px, py, pz, 0.75, dt);
        }
      case 'telegraph':
        if (e.timer <= 0) {
          e.state = 'lunge';
          e.timer = 0.45;
          e.lungeX = px;
          e.lungeY = py;
        }
      case 'lunge':
        final d = max(0.01, _dist(e.x, e.y, e.lungeX, e.lungeY));
        final step = 5.5 * dt;
        _moveEnemy(e, (e.lungeX - e.x) / d * step, (e.lungeY - e.y) / d * step);
        if (pd < 0.62 && e.z == pz) {
          _startCarry(e);
        } else if (e.timer <= 0) {
          e.state = 'stunned';
          e.timer = 0.7;
          e.cooldown = 1.8;
        }
      case 'carry':
        breakFree += dt * inputMag * 0.55;
        if (breakFree >= 1) {
          grabbed = false;
          breakFree = 0;
          px = e.x;
          py = e.y;
          pz = e.z;
          e.state = 'stunned';
          e.timer = 2.0;
          e.cooldown = 3.0;
          _say('You break free!');
          break;
        }
        final wp = e.carryIdx < e.carryPath.length
            ? e.carryPath[e.carryIdx]
            : null;
        if (wp == null || e.timer <= 0) {
          grabbed = false;
          breakFree = 0;
          px = e.x;
          py = e.y;
          pz = e.z;
          e.state = 'stunned';
          e.timer = 1.2;
          e.cooldown = 3.5;
          _damage(10);
          _say('Carried deeper.');
          break;
        }
        final beforeX = e.x;
        final beforeY = e.y;
        _moveToward(e, wp.x + 0.5, wp.y + 0.5, wp.z, 2.1, dt);
        if (e.cell == wp && _dist(e.x, e.y, wp.x + 0.5, wp.y + 0.5) < 0.2) {
          e.carryIdx += 1;
        }
        final mx = e.x - beforeX;
        final my = e.y - beforeY;
        final ml = sqrt(mx * mx + my * my);
        pz = e.z;
        if (ml > 0.001) {
          px = e.x - mx / ml * 0.45;
          py = e.y - my / ml * 0.45;
        } else {
          px = e.x;
          py = e.y + 0.45;
        }
      case 'stunned':
        if (e.timer <= 0) e.state = pd < 4.5 ? 'drift' : 'idle';
      default:
        e.state = 'idle';
    }
  }

  void _startCarry(Enemy e) {
    final dist = _distances(playerCell);
    final curDist = dist[playerCell] ?? 0;
    final candidates =
        maze.rooms
            .where(
              (r) =>
                  (dist[r.position] ?? 0) > curDist &&
                  !r.isExit &&
                  _reachable(e.cell, r.position),
            )
            .toList()
          ..sort((a, b) {
            final da = (dist[a.position]! - (curDist + 4)).abs();
            final db = (dist[b.position]! - (curDist + 4)).abs();
            return da.compareTo(db);
          });
    final dest = candidates.isEmpty ? e.cell : candidates.first.position;
    // Rebuild the path room by room.
    final path = <Vec3>[];
    var cur = e.cell;
    while (cur != dest) {
      final next = _nextStep(cur, dest);
      if (next == null) break;
      path.add(next);
      cur = next;
    }
    e.carryPath = path;
    e.carryIdx = 0;
    e.state = 'carry';
    e.timer = 7;
    grabbed = true;
    breakFree = 0;
    _say('Taken! Struggle — move and Strike to break free!');
  }

  // --- Fetch (veteran): real danger -----------------------------------

  void _updateFetch(Enemy e, double dt) {
    final pd = e.z == pz ? _dist(e.x, e.y, px, py) : double.infinity;
    e.timer -= dt;
    switch (e.state) {
      case 'idle':
        if (pd < 5) {
          e.state = 'stalk';
        } else {
          _moveToward(e, e.homeX, e.homeY, e.homeZ, 0.8, dt);
        }
      case 'stalk':
        if (pd > 6) {
          e.state = 'idle';
        } else if (pd < 1.35 && e.cooldown <= 0) {
          e.state = 'windup';
          e.timer = 0.7;
        } else if (pd > 1.1) {
          _moveToward(e, px, py, pz, 1.15, dt);
        }
      case 'windup':
        if (pd > 2.1) {
          e.state = 'stalk';
          e.cooldown = 0.8;
        } else if (e.timer <= 0) {
          if (pd < 1.85 && e.z == pz) {
            _damage(18);
            final d = max(0.01, pd);
            _knockPlayer((px - e.x) / d * 0.7, (py - e.y) / d * 0.7);
            _say('Fetch strikes!');
          }
          e.state = 'retreat';
          e.timer = 1.2;
          e.cooldown = 2.2;
        }
      case 'retreat':
        _moveToward(e, e.homeX, e.homeY, e.homeZ, 2.0, dt);
        if (e.timer <= 0) e.state = 'stalk';
      default:
        e.state = 'idle';
    }
  }

  // --- the Double (heart): boss, melts, one swap ----------------------

  void _updateDouble(Enemy e, double dt) {
    final pd = e.z == pz ? _dist(e.x, e.y, px, py) : double.infinity;
    e.timer -= dt;
    if (!e.awake) {
      if ((shardsComplete && pd < 4) || pd < 0.8) {
        e.awake = true;
        e.state = 'chase';
      } else {
        return;
      }
    }
    if (e.swapTimer > 0 && e.state == 'chase') {
      e.swapTimer -= dt;
      if (e.swapTimer <= 0 && !e.swapUsed && pd < 4.5) {
        e.state = 'swap-telegraph';
        e.timer = 0.85;
      }
    }
    switch (e.state) {
      case 'dormant':
        e.state = 'chase';
      case 'melt':
        if (e.timer <= 0) e.state = 'chase';
      case 'stunned':
        if (e.timer <= 0) e.state = 'chase';
      case 'swap-telegraph':
        if (e.timer <= 0) {
          final tx = px;
          final ty = py;
          final tz = pz;
          px = e.x;
          py = e.y;
          pz = e.z;
          e.x = tx;
          e.y = ty;
          e.z = tz;
          e.swapUsed = true;
          e.state = 'stunned';
          e.timer = 0.8;
          e.cooldown = 1.6;
          _say('It swaps places with you!');
        }
      case 'slam-windup':
        if (e.timer <= 0) {
          if (pd < 2.0 && e.z == pz) {
            _damage(e.melted ? 12 : 15);
            final d = max(0.01, pd);
            _knockPlayer((px - e.x) / d * 0.8, (py - e.y) / d * 0.8);
          }
          e.state = 'chase';
          e.cooldown = e.melted ? 1.4 : 2.0;
        }
      default: // chase
        if (pd > 5 && !shardsComplete) {
          _moveToward(e, e.homeX, e.homeY, e.homeZ, 1.0, dt);
        } else if (pd < 1.6 && e.cooldown <= 0 && e.z == pz) {
          e.state = 'slam-windup';
          e.timer = e.melted ? 0.45 : 0.65;
        } else if (pd > 1.05) {
          _moveToward(e, px, py, pz, e.melted ? 1.5 : 0.85, dt);
        }
    }
  }

  String _computeCue() {
    double near(EnemyKind kind) {
      final e = enemies.firstWhere((x) => x.kind == kind);
      return e.alive && e.z == pz && _reachable(e.cell, playerCell)
          ? _dist(e.x, e.y, px, py)
          : double.infinity;
    }

    if (grabbed) return 'Taken! Struggle — move and Strike to break free!';
    final dbl = doubleEnemy;
    if (dbl.alive && dbl.state == 'swap-telegraph') {
      return 'It tries to swap places — Strike to interrupt!';
    }
    if (dbl.alive && dbl.state == 'melt') {
      return 'It melts into your shape. No halo.';
    }
    final usher = enemies.firstWhere((e) => e.kind == EnemyKind.usher);
    if (usher.alive && usher.state == 'telegraph') {
      return 'The Usher lunges — move!';
    }
    final fetch = enemies.firstWhere((e) => e.kind == EnemyKind.fetch);
    if (fetch.alive && fetch.state == 'windup') {
      return 'Fetch strikes — get back!';
    }
    if (near(EnemyKind.fetch) < 3.2) {
      return 'Exactly your shape. No halo. Closeness is the warning.';
    }
    if (dbl.alive && dbl.awake && near(EnemyKind.doubleEnemy) < 4.5) {
      return dbl.melted
          ? 'The Double wears your shape. Finish it.'
          : 'The Double guards the heart. Strike it down.';
    }
    if (dbl.alive && !dbl.awake && near(EnemyKind.doubleEnemy) < 2.2) {
      return 'Something guards the heart. Gather your shards first.';
    }
    if (usher.alive && usher.state == 'drift' && near(EnemyKind.usher) < 3.5) {
      return "The Usher drifts closer. Don't let it take you.";
    }
    if (near(EnemyKind.extra) < 3.5) {
      return "Your shape, wrong colour. It moves against you — don't follow it.";
    }
    return '';
  }
}
