import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lumen/core/models/track.dart';
import 'package:lumen/data/local/database.dart';

void main() {
  test('AppDatabase persists liked tracks and play history', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    const track = Track(
      id: 'dQw4w9WgXcQ',
      title: 'Test Track',
      artist: 'Test Artist',
      album: 'Test Album',
      duration: Duration(seconds: 212),
    );

    final liked = await db.toggleLike(track);
    expect(liked, isTrue);

    final likedList = await db.watchLikedTracks().first;
    expect(likedList, hasLength(1));
    expect(likedList.first.id, equals('dQw4w9WgXcQ'));

    await db.recordPlayHistory(track);
    final history = await db.watchHistory().first;
    expect(history, hasLength(1));
  });
}
