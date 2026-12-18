// A newly added subscription draws a random notification epoch. On the web
// `1 << 32` is 0 (JavaScript shifts are 32-bit), so `nextInt(1 << 32)` threw
// a RangeError and no feed could be added there. Run on the VM and with `--platform chrome`.
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/models/feed_subscription.dart';

void main() {
  test('a new subscription gets a notification epoch', () {
    final a = FeedSubscription(
      url: 'https://a.test/feed',
      name: 'A',
      category: 'News',
    );
    final b = FeedSubscription(
      url: 'https://b.test/feed',
      name: 'B',
      category: 'News',
    );
    expect(a.notificationEpoch, isNotEmpty);
    expect(a.notificationEpoch, isNot(b.notificationEpoch));
  });
}
