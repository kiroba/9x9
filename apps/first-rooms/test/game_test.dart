import 'package:first_rooms/game.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('alpha builds: maze, 5 shards, four enemies, Double at exit', () {
    final game = Game();
    expect(game.maze.rooms.length, greaterThan(100));
    expect(
      game.pickups.where((p) => p.kind == 'shard').length,
      Game.shardsToWin,
    );
    expect(game.enemies.length, 4);
    expect(game.enemies.map((e) => e.kind).toSet(), {
      EnemyKind.extra,
      EnemyKind.usher,
      EnemyKind.fetch,
      EnemyKind.doubleEnemy,
    });
    expect(game.doubleEnemy.cell, game.maze.exitRoom.position);
    expect(game.doubleEnemy.awake, isFalse);
    expect(game.exitUnlocked, isFalse);
  });

  test('update runs and health stays bounded', () {
    final game = Game()..start();
    for (var i = 0; i < 120; i++) {
      game.update(
        1 / 60,
        moveX: 0,
        moveY: -1,
        turnRate: 0.1,
        strike: i % 30 == 0,
      );
    }
    expect(game.health, inInclusiveRange(0, 100));
    expect(game.phase, isNot(GamePhase.menu));
  });

  test('exit stays locked until shards and Double are done', () {
    final game = Game()..start();
    game.shards = Game.shardsToWin;
    expect(game.shardsComplete, isTrue);
    expect(game.exitUnlocked, isFalse);
    game.doubleDefeated = true;
    expect(game.exitUnlocked, isTrue);
  });
}
