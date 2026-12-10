import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/utils/host_key.dart';

/// Characterizes the rate-limit bucket key shared by `HostPacer` and
/// `FeedBackoff`. Merging two spellings costs at most one pacing gap;
/// splitting two spellings of one rate limiter invites a 429 burst — so
/// the key errs towards merging.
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

  test('unparseable or host-less input yields an empty key', () {
    expect(hostKey('not a url'), '');
    expect(hostKey('file:///tmp/feed.xml'), '');
    expect(hostKey('http://[::1'), '');
  });
}
