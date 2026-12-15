// 9x9: First Rooms — native alpha shell.
//
// First-person raycast rendering, math/vector art only, no skins.
// ENEMIES NEVER HAVE HALOS. The player is an Echo; no halo is the
// tell — especially for Fetch and the Double.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';

import 'game.dart';

void main() => runApp(const FirstRoomsApp());

class FirstRoomsApp extends StatelessWidget {
  const FirstRoomsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '9x9: First Rooms',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const GameScreen(),
    );
  }
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin {
  final Game game = Game();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  final FocusNode _focus = FocusNode();
  final Set<LogicalKeyboardKey> _keys = {};

  Offset _joy = Offset.zero;
  int? _joyPointer;
  Offset _joyCenter = Offset.zero;
  int? _turnPointer;
  double _turnRate = 0;
  bool _strikeHeld = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero
        ? 0.016
        : (now - _last).inMicroseconds / 1000000;
    _last = now;

    var moveX = _joy.dx;
    var moveY = _joy.dy;
    var turn = _turnRate;
    bool down(LogicalKeyboardKey k) => _keys.contains(k);
    if (down(LogicalKeyboardKey.keyW) || down(LogicalKeyboardKey.arrowUp)) {
      moveY -= 1;
    }
    if (down(LogicalKeyboardKey.keyS) || down(LogicalKeyboardKey.arrowDown)) {
      moveY += 1;
    }
    if (down(LogicalKeyboardKey.keyA)) moveX -= 1;
    if (down(LogicalKeyboardKey.keyD)) moveX += 1;
    if (down(LogicalKeyboardKey.arrowLeft) || down(LogicalKeyboardKey.keyQ)) {
      turn -= 2.4;
    }
    if (down(LogicalKeyboardKey.arrowRight) || down(LogicalKeyboardKey.keyE)) {
      turn += 2.4;
    }
    final strike =
        _strikeHeld ||
        down(LogicalKeyboardKey.space) ||
        down(LogicalKeyboardKey.keyF);

    game.update(dt, moveX: moveX, moveY: moveY, turnRate: turn, strike: strike);
    _turnRate = 0;
    if (mounted) setState(() {});
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      _keys.add(event.logicalKey);
      if (event.logicalKey == LogicalKeyboardKey.keyR &&
          game.phase != GamePhase.playing) {
        game.restart();
      }
      if (event.logicalKey == LogicalKeyboardKey.keyU) game.goVertical(true);
      if (event.logicalKey == LogicalKeyboardKey.keyJ) {
        game.goVertical(false);
      }
    } else if (event is KeyUpEvent) {
      _keys.remove(event.logicalKey);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            return Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: _ScenePainter(game)),
                ),
                // Drag to turn (right two-thirds of the screen).
                Positioned(
                  left: size.width / 3,
                  top: 0,
                  right: 0,
                  bottom: 0,
                  child: Listener(
                    onPointerDown: (e) => _turnPointer = e.pointer,
                    onPointerMove: (e) {
                      if (e.pointer == _turnPointer) {
                        _turnRate += e.delta.dx * 0.35;
                      }
                    },
                    onPointerUp: (e) {
                      if (e.pointer == _turnPointer) _turnPointer = null;
                    },
                    onPointerCancel: (e) {
                      if (e.pointer == _turnPointer) _turnPointer = null;
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
                _hud(size),
                _joystick(size),
                _buttons(size),
                if (game.phase != GamePhase.playing) _overlay(),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _hud(Size size) {
    final room = game.playerRoom;
    final band = room?.bandName ?? '';
    final intermediate = game.keycards.carriedCount(KeyBand.intermediate);
    final veteran = game.keycards.carriedCount(KeyBand.veteran);
    return Positioned(
      left: 12,
      top: 12,
      right: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Health ${game.health.round()}   '
                      'Shards ${game.shards}/${Game.shardsToWin}   '
                      'Layer ${game.pz + 1} · $band',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        shadows: [Shadow(blurRadius: 4)],
                      ),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      width: 180,
                      child: LinearProgressIndicator(
                        value: (game.health / 100).clamp(0, 1).toDouble(),
                        minHeight: 8,
                        backgroundColor: Colors.white24,
                        color: game.health > 30
                            ? const Color(0xFF2EE6C8)
                            : Colors.redAccent,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Keycards: intermediate $intermediate · veteran $veteran'
                      '${game.exitUnlocked ? '   EXIT OPEN' : ''}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        shadows: [Shadow(blurRadius: 4)],
                      ),
                    ),
                    if (game.bossHp != null)
                      Text(
                        'The Double: ${game.bossHp} HP',
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          shadows: [Shadow(blurRadius: 4)],
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                width: 132,
                height: 132,
                child: CustomPaint(painter: _MinimapPainter(game)),
              ),
            ],
          ),
          if (game.cue.isNotEmpty)
            Text(
              game.cue,
              style: TextStyle(
                color: game.fetchProximity > 0.4
                    ? Colors.redAccent
                    : const Color(0xFFFFD166),
                fontSize: 15,
                fontWeight: FontWeight.bold,
                shadows: const [Shadow(blurRadius: 4)],
              ),
            ),
          if (game.notice.isNotEmpty)
            Text(
              game.notice,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                shadows: [Shadow(blurRadius: 4)],
              ),
            ),
          if (game.grabbed)
            SizedBox(
              width: 180,
              child: LinearProgressIndicator(
                value: game.breakFree.clamp(0, 1).toDouble(),
                minHeight: 8,
                backgroundColor: Colors.white24,
                color: Colors.orangeAccent,
              ),
            ),
        ],
      ),
    );
  }

  Widget _joystick(Size size) {
    const base = 120.0;
    return Positioned(
      left: 24,
      bottom: 24,
      width: base,
      height: base,
      child: Listener(
        onPointerDown: (e) {
          _joyPointer = e.pointer;
          _joyCenter = e.localPosition;
          _joy = Offset.zero;
        },
        onPointerMove: (e) {
          if (e.pointer != _joyPointer) return;
          final delta = e.localPosition - _joyCenter;
          final clamped = Offset(
            delta.dx.clamp(-40, 40).toDouble(),
            delta.dy.clamp(-40, 40).toDouble(),
          );
          _joy = Offset(clamped.dx / 40, clamped.dy / 40);
        },
        onPointerUp: (e) {
          if (e.pointer == _joyPointer) {
            _joyPointer = null;
            _joy = Offset.zero;
          }
        },
        onPointerCancel: (e) {
          if (e.pointer == _joyPointer) {
            _joyPointer = null;
            _joy = Offset.zero;
          }
        },
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white10,
            border: Border.all(color: Colors.white38),
          ),
          child: Center(
            child: Transform.translate(
              offset: Offset(_joy.dx * 32, _joy.dy * 32),
              child: Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white30,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buttons(Size size) {
    return Positioned(
      right: 24,
      bottom: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (game.canGoUp) _roundButton('UP', () => game.goVertical(true)),
          if (game.canGoDown) ...[
            const SizedBox(height: 10),
            _roundButton('DOWN', () => game.goVertical(false)),
          ],
          const SizedBox(height: 10),
          Listener(
            onPointerDown: (_) => _strikeHeld = true,
            onPointerUp: (_) => _strikeHeld = false,
            onPointerCancel: (_) => _strikeHeld = false,
            child: Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: game.strikeFlash > 0
                    ? const Color(0xFF2EE6C8)
                    : Colors.white24,
                border: Border.all(color: Colors.white54),
              ),
              child: const Center(
                child: Text(
                  'STRIKE',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundButton(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white24,
          border: Border.all(color: Colors.white54),
        ),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  Widget _overlay() {
    final (title, body, action) = switch (game.phase) {
      GamePhase.menu => (
        '9x9: First Rooms',
        'Gather 5 shards. Defeat the Double at the heart. Reach the exit.\n'
            'Joystick / WASD to move · drag to turn · Strike to fight.\n'
            'Nothing here has a halo. That is the tell.',
        'ENTER',
      ),
      GamePhase.won => (
        'You escaped the First Rooms',
        'Time ${game.elapsed.round()}s · health ${game.health.round()}',
        'RUN AGAIN',
      ),
      GamePhase.lost => (
        'The rooms keep you',
        'Shards ${game.shards}/${Game.shardsToWin} · '
            'time ${game.elapsed.round()}s',
        'TRY AGAIN',
      ),
      GamePhase.playing => ('', '', ''),
    };
    return Positioned.fill(
      child: Container(
        color: Colors.black54,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                body,
                style: const TextStyle(color: Colors.white70, fontSize: 16),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () {
                  if (game.phase == GamePhase.menu) {
                    game.start();
                  } else {
                    game.restart();
                  }
                  _focus.requestFocus();
                },
                child: Text(action),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- rendering ---------------------------------------------------------

class _Hit {
  _Hit(this.distance, this.vertical, this.room);
  final double distance;
  final bool vertical; // hit an east/west wall
  final MazeRoom? room;
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.game);
  final Game game;

  /// DDA across room boundaries on the player's layer. A boundary with
  /// no door (or a locked door) is a wall; a door lets the ray into
  /// the next room.
  _Hit _cast(double rayAngle) {
    final dirX = cos(rayAngle);
    final dirY = sin(rayAngle);
    var cellX = game.px.floor();
    var cellY = game.py.floor();
    final stepX = dirX >= 0 ? 1 : -1;
    final stepY = dirY >= 0 ? 1 : -1;
    final deltaX = dirX == 0 ? 1e9 : (1 / dirX).abs();
    final deltaY = dirY == 0 ? 1e9 : (1 / dirY).abs();
    var sideX = dirX == 0
        ? 1e9
        : (dirX > 0 ? cellX + 1 - game.px : game.px - cellX) * deltaX;
    var sideY = dirY == 0
        ? 1e9
        : (dirY > 0 ? cellY + 1 - game.py : game.py - cellY) * deltaY;

    for (var i = 0; i < 40; i++) {
      final vertical = sideX < sideY;
      final dist = vertical ? sideX : sideY;
      final from = Vec3(cellX, cellY, game.pz);
      final room = game.maze.roomAt(from);
      final Direction dir;
      if (vertical) {
        dir = stepX > 0 ? Direction.east : Direction.west;
      } else {
        dir = stepY > 0 ? Direction.north : Direction.south;
      }
      final passable =
          room != null &&
          room.doors.contains(dir) &&
          game.keycards.doorKeyBand(from, dir) == null &&
          game.maze.roomAt(from + dir.offset) != null;
      if (!passable) return _Hit(dist, vertical, room);
      if (vertical) {
        cellX += stepX;
        sideX += deltaX;
      } else {
        cellY += stepY;
        sideY += deltaY;
      }
      if (dist > 8) return _Hit(dist, vertical, room);
    }
    return _Hit(8, true, game.playerRoom);
  }

  Color _wallColor(MazeRoom? room, double dist, bool vertical) {
    var base = switch (room?.bandName) {
      'beginner' => const Color(0xFF2A6F6A),
      'intermediate' => const Color(0xFF5B4A8A),
      'veteran' => const Color(0xFF8A3B3B),
      'heart' => const Color(0xFFB8860B),
      _ => const Color(0xFF3A4A5A),
    };
    if (room?.isHazard ?? false) base = const Color(0xFF7A2E2E);
    final shade = (1 / (1 + dist * 0.45)) * (vertical ? 1.0 : 0.72);
    return Color.fromARGB(
      255,
      (base.r * 255 * shade).round().clamp(0, 255),
      (base.g * 255 * shade).round().clamp(0, 255),
      (base.b * 255 * shade).round().clamp(0, 255),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final horizon = size.height / 2;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, horizon),
      Paint()..color = const Color(0xFF0B1020),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, horizon, size.width, horizon),
      Paint()..color = const Color(0xFF141A26),
    );
    if (game.fetchProximity > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..color = Colors.red.withValues(alpha: game.fetchProximity * 0.18),
      );
    }

    const fov = 1.15;
    const strip = 4.0;
    final depths = <double>[];
    for (var x = 0.0; x < size.width; x += strip) {
      final cameraX = 2 * x / size.width - 1;
      final rayAngle = game.angle + atan(cameraX * tan(fov / 2));
      final hit = _cast(rayAngle);
      final corrected = max(0.05, hit.distance * cos(rayAngle - game.angle));
      depths.add(corrected);
      final wallH = size.height / corrected;
      canvas.drawRect(
        Rect.fromLTWH(x, horizon - wallH / 2, strip + 1, wallH),
        Paint()..color = _wallColor(hit.room, corrected, hit.vertical),
      );
    }

    _sprites(canvas, size, depths, strip, fov);

    // Strike arc.
    if (game.strikeFlash > 0) {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(size.width / 2, horizon),
          width: size.width * 0.5,
          height: size.height * 0.5,
        ),
        -0.6,
        1.2,
        false,
        Paint()
          ..color = const Color(0xFF2EE6C8).withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6,
      );
    }
  }

  void _sprites(
    Canvas canvas,
    Size size,
    List<double> depths,
    double strip,
    double fov,
  ) {
    final items = <(double, double, void Function(double, double, double))>[];

    void add(double wx, double wy, void Function(double, double, double) draw) {
      final dx = wx - game.px;
      final dy = wy - game.py;
      final dist = sqrt(dx * dx + dy * dy);
      if (dist < 0.15 || dist > 8) return;
      var rel = atan2(dy, dx) - game.angle;
      while (rel > pi) {
        rel -= 2 * pi;
      }
      while (rel < -pi) {
        rel += 2 * pi;
      }
      if (rel.abs() > fov) return;
      final screenX = size.width / 2 * (1 + tan(rel) / tan(fov / 2));
      final idx = (screenX / strip).floor().clamp(0, depths.length - 1);
      if (depths[idx] < dist - 0.25) return; // behind a wall
      items.add((dist, screenX, draw));
    }

    for (final p in game.pickups) {
      if (p.taken || p.cell.z != game.pz) continue;
      add(p.cell.x + 0.5, p.cell.y + 0.5, (sx, horizon, h) {
        final s = h * 0.16;
        final paint = Paint()
          ..color = p.kind == 'shard'
              ? const Color(0xFFFFD166)
              : const Color(0xFF7CFC9A);
        if (p.kind == 'shard') {
          final path = Path()
            ..moveTo(sx, horizon - s)
            ..lineTo(sx + s * 0.6, horizon)
            ..lineTo(sx, horizon + s)
            ..lineTo(sx - s * 0.6, horizon)
            ..close();
          canvas.drawPath(path, paint);
        } else {
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset(sx, horizon),
              width: s,
              height: s * 0.3,
            ),
            paint,
          );
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset(sx, horizon),
              width: s * 0.3,
              height: s,
            ),
            paint,
          );
        }
      });
    }

    // Keycards lying in rooms on this layer.
    for (final room in game.maze.rooms) {
      if (room.position.z != game.pz) continue;
      final cards = game.keycards.keycardsInRoom(room.position);
      if (cards.isEmpty) continue;
      final band = cards.first;
      add(room.position.x + 0.5, room.position.y + 0.5, (sx, horizon, h) {
        final w = h * 0.22;
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(sx, horizon + h * 0.1),
            width: w,
            height: w * 0.62,
          ),
          Paint()
            ..color = band == KeyBand.intermediate
                ? const Color(0xFFB388FF)
                : const Color(0xFFFF8A65),
        );
      });
    }

    // Exit marker.
    final exit = game.maze.exitRoom.position;
    if (exit.z == game.pz) {
      add(exit.x + 0.5, exit.y + 0.5, (sx, horizon, h) {
        canvas.drawCircle(
          Offset(sx, horizon),
          h * 0.2,
          Paint()
            ..color = game.exitUnlocked
                ? const Color(0xFF2EE6C8)
                : Colors.white38
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4,
        );
      });
    }

    for (final e in game.enemies) {
      if (!e.alive || e.z != game.pz) continue;
      add(e.x, e.y, (sx, horizon, h) => _drawEnemy(canvas, e, sx, horizon, h));
    }

    items.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (dist, screenX, draw) in items) {
      draw(screenX, size.height / 2, size.height / max(0.2, dist));
    }
  }

  /// Vector figure. NO HALO — ever. Colour/shape is the identity:
  /// Extra wrong colour, Usher tall and thin, Fetch exact player teal,
  /// Double large and dark until it melts into player teal.
  void _drawEnemy(Canvas canvas, Enemy e, double sx, double horizon, double h) {
    final (color, widthFactor, heightFactor) = switch (e.kind) {
      EnemyKind.extra => (const Color(0xFFFF4FD8), 0.34, 0.78),
      EnemyKind.usher => (const Color(0xFF9AA7FF), 0.22, 0.95),
      EnemyKind.fetch => (const Color(0xFF2EE6C8), 0.34, 0.78),
      EnemyKind.doubleEnemy =>
        e.melted
            ? (const Color(0xFF2EE6C8), 0.34, 0.78)
            : (const Color(0xFF1A1A24), 0.55, 1.05),
    };
    final bodyH = h * heightFactor;
    final bodyW = h * widthFactor;
    final top = horizon - bodyH / 2;
    final paint = Paint()..color = e.flash > 0 ? Colors.white : color;
    // Body: tapered shape.
    final body = Path()
      ..moveTo(sx - bodyW / 2, top + bodyH)
      ..lineTo(sx - bodyW * 0.32, top + bodyH * 0.28)
      ..lineTo(sx + bodyW * 0.32, top + bodyH * 0.28)
      ..lineTo(sx + bodyW / 2, top + bodyH)
      ..close();
    canvas.drawPath(body, paint);
    // Head.
    canvas.drawCircle(Offset(sx, top + bodyH * 0.16), bodyW * 0.3, paint);
    // Eyes (the Double's are red; nobody gets a halo).
    final eye = Paint()
      ..color = e.kind == EnemyKind.doubleEnemy && !e.melted
          ? Colors.redAccent
          : Colors.black87;
    canvas.drawCircle(
      Offset(sx - bodyW * 0.12, top + bodyH * 0.16),
      max(1.5, bodyW * 0.05),
      eye,
    );
    canvas.drawCircle(
      Offset(sx + bodyW * 0.12, top + bodyH * 0.16),
      max(1.5, bodyW * 0.05),
      eye,
    );
    if (e.kind == EnemyKind.usher && e.state == 'telegraph') {
      canvas.drawCircle(
        Offset(sx, top + bodyH * 0.16),
        bodyW * 0.55,
        Paint()
          ..color = Colors.redAccent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScenePainter old) => true;
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter(this.game);
  final Game game;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black54);
    final cell = size.width / Maze.size;
    Offset at(int x, int y) => Offset(x * cell, size.height - (y + 1) * cell);

    for (final room in game.maze.rooms) {
      if (room.position.z != game.pz) continue;
      final seen = game.visited.contains(room.position);
      final color = room.isExit
          ? const Color(0xFFFFD166)
          : room.isHazard
          ? const Color(0xFF7A2E2E)
          : seen
          ? const Color(0xFF2EE6C8)
          : Colors.white24;
      canvas.drawRect(
        at(room.position.x, room.position.y) & Size(cell - 1, cell - 1),
        Paint()
          ..color = color.withValues(alpha: seen || room.isExit ? 0.9 : 0.5),
      );
    }
    for (final p in game.pickups) {
      if (p.taken || p.cell.z != game.pz || p.kind != 'shard') continue;
      canvas.drawCircle(
        at(p.cell.x, p.cell.y) + Offset(cell / 2, cell / 2),
        2.5,
        Paint()..color = const Color(0xFFFFD166),
      );
    }
    for (final e in game.enemies) {
      if (!e.alive || e.z != game.pz) continue;
      canvas.drawCircle(
        Offset(e.x * cell, size.height - e.y * cell),
        3,
        Paint()..color = Colors.redAccent,
      );
    }
    final player = Offset(game.px * cell, size.height - game.py * cell);
    canvas.drawCircle(player, 4, Paint()..color = Colors.white);
    canvas.drawLine(
      player,
      player + Offset(cos(game.angle) * 10, -sin(game.angle) * 10),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter old) => true;
}
