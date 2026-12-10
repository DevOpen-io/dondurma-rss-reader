import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/utils/host_key.dart';

/// Characterizes the rate-limit bucket key shared by `HostPacer` and
/// `FeedBackoff`. Merging two spellings costs one pacing gap per request
/// and a shared host cooldown (local estimate ≤ 90 min, server
/// `Retry-After` ≤ 24 h); splitting two spellings of one rate limiter
/// invites a 429 burst — www↔apex redirects are common and a feed's 429
/// is recorded against its subscription host — so the key errs towards
/// merging. Persisted host cooldowns are stored under these keys: a
/// format change must keep reading the old ones.
void main() {
  test('www. and the bare domain share a bucket', () {
    expect(
      hostKey('https://www.reddit.com/r/a/.rss'),
      hostKey('https://reddit.com/r/b/.rss'),
    );
    expect(
      hostKey('https://www.example.com/feed'),
      hostKey('https://example.com/other'),
    );
  });

  test('host case and an explicit default port do not split a bucket', () {
    expect(hostKey('https://Example.COM/feed'), 'example.com:443');
    expect(hostKey('https://example.com:443/feed'), 'example.com:443');
    expect(hostKey('http://example.com:80/feed'), 'example.com:80');
  });

  test('independent subdomains keep separate buckets', () {
    expect(
      hostKey('https://blog.example.com/feed'),
      isNot(hostKey('https://news.example.com/feed')),
    );
    expect(
      hostKey('https://blog.example.com/feed'),
      isNot(hostKey('https://example.com/feed')),
    );
  });

  test('a non-default port is its own origin', () {
    expect(hostKey('http://localhost:8080/feed'), 'localhost:8080');
    expect(
      hostKey('http://localhost:8080/feed'),
      isNot(hostKey('http://localhost:8081/feed')),
    );
  });

  test('scheme default ports separate http from https', () {
    expect(hostKey('http://example.com/feed'), 'example.com:80');
    expect(hostKey('https://example.com/feed'), 'example.com:443');
  });

  test('IP literals keep their address and port', () {
    expect(hostKey('http://192.168.1.10:8080/rss'), '192.168.1.10:8080');
    expect(hostKey('http://[::1]:8080/rss'), '::1:8080');
    expect(
      hostKey('http://[::1]/rss'),
      isNot(hostKey('http://[::1]:8080/rss')),
    );
  });

  test('IPv6 keys stay unambiguous for reachable http(s) origins', () {
    // A non-zero port is always appended for http(s), so the last colon
    // separates host from port: `[::1:80]` and `[::1]:80` cannot collide.
    expect(hostKey('http://[::1]:80/rss'), '::1:80');
    expect(hostKey('http://[::1]/rss'), '::1:80');
    expect(hostKey('http://[::1:80]/rss'), '::1:80:80');
    expect(
      hostKey('http://[::1:80]/rss'),
      isNot(hostKey('http://[::1]:80/rss')),
    );
    expect(hostKey('https://[::1]/rss'), '::1:443');
    // Colliding keys need a key without a port: an explicit port 0 or a
    // non-http scheme. Neither can be fetched (port 0 is unconnectable;
    // non-http(s) feeds and redirect targets are refused), so such a URL
    // never earns a host cooldown — the ambiguity cannot block anything.
    expect(hostKey('http://[::1:80]:0/rss'), hostKey('http://[::1]/rss'));
    expect(hostKey('foo://[::1:80]/rss'), hostKey('http://[::1]/rss'));
  });

  test('spellings that are not merged keep separate buckets', () {
    // Only `www.` is stripped — other aliases stay independent buckets.
    expect(
      hostKey('https://old.reddit.com/r/a/.rss'),
      isNot(hostKey('https://reddit.com/r/a/.rss')),
    );
    expect(hostKey('http://example.com./feed'), 'example.com.:80');
    expect(
      hostKey('http://[0:0:0:0:0:0:0:1]/rss'),
      isNot(hostKey('http://[::1]/rss')),
    );
  });

  test('unparseable or host-less input yields an empty key', () {
    expect(hostKey('not a url'), '');
    expect(hostKey('file:///tmp/feed.xml'), '');
    expect(hostKey('http://[::1'), '');
  });
}
