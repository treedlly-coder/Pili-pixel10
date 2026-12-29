/// A URL must remain valid long enough to hand off to the player.
bool freshMediaUri(Uri url, int unixSeconds) {
  try {
    for (final key in const ['deadline', 'expires']) {
      final value = url.queryParameters[key];
      if (value != null && (int.tryParse(value) ?? 0) <= unixSeconds + 30) return false;
    }
    return true;
  } on FormatException {
    return false;
  }
}

const _relay = 'proxy-tf-all-ws.bilivideo.com';

bool validMediaAddress(String value, int unixSeconds) {
  final url = Uri.tryParse(value);
  if (url == null || !url.isScheme('https') || url.host.isEmpty ||
      url.userInfo.isNotEmpty || url.hasFragment || !freshMediaUri(url, unixSeconds)) {
    return false;
  }
  // A deferred proxy candidate must not outlive its enclosed URL.
  if (url.host == _relay && url.queryParameters.containsKey('url')) {
    final inner = Uri.tryParse(url.queryParameters['url']!);
    return inner != null && _canRelay(inner) && freshMediaUri(inner, unixSeconds);
  }
  return true;
}

final _upos = RegExp(r'^upos-[a-z0-9]+-mirror[a-z0-9]+\.bilivideo\.com$');
bool isUposMirror(Uri uri) => _upos.hasMatch(uri.host);

/// Edge resource paths and incomplete parameter sets cannot be moved to UPOS.
bool canReplaceAsUpos(Uri uri) {
  if (!uri.path.startsWith('/upgcxcode/')) return false;
  final fields = uri.queryParameters;
  return (fields['uparams'] ?? '').split(',').every((key) =>
      key.trim().isEmpty || fields[key.trim()]?.isNotEmpty == true);
}

bool _canRelay(Uri u) => u.isScheme('https') && u.userInfo.isEmpty &&
    !u.hasFragment && u.path.startsWith('/v1/resource/') &&
    (u.host.endsWith('.mcdn.bilivideo.com') || u.host.endsWith('.mcdn.bilivideo.cn'));

/// Shared by first open, backup, renewal and diagnostics. Keep the exact
/// API bytes, including escapes in signed queries. Only return fixed labels.
(String?, String) _classify(String raw, int now) {
  final u = Uri.tryParse(raw);
  if (u == null || !u.isScheme('https') || u.userInfo.isNotEmpty || u.hasFragment ||
      !const ['.bilivideo.com', '.bilivideo.cn', '.acgvideo.com', '.akamaized.net']
          .any(u.host.endsWith)) return (null, '受限');
  if (!validMediaAddress(raw, now)) return (null, '时效');
  if (_canRelay(u)) {
    return (Uri.https(_relay, '/', {'url': raw}).toString(), '代理');
  }
  if (u.path.startsWith('/v1/resource/')) return (null, '边缘路径');
  if (u.port != 443) return (null, '非标端口');
  if (u.host.contains('.mcdn.')) return (null, '边缘节点');
  if (u.path.startsWith('/upgcxcode/') && !canReplaceAsUpos(u)) {
    return (null, '参数缺失');
  }
  if (u.queryParameters['os'] == 'mcdn') {
    if (!isUposMirror(u) || !canReplaceAsUpos(u)) return (null, '专用地址');
    return (raw, '原始镜像');
  }
  return (raw, '普通');
}

Iterable<String> defaultMediaCandidates(Iterable<String> urls, int now) {
  final direct = <String>{}, relays = <String>{};
  for (final raw in urls) {
    final (address, _) = _classify(raw, now);
    if (address == null) continue;
    (address == raw ? direct : relays).add(address);
  }
  return direct.followedBy(relays);
}

String trackSummary(String active, Iterable<String> urls, int now) {
  final counts = <String, int>{};
  for (final raw in urls) {
    final (address, kind) = _classify(raw, now);
    final label = address == null ? kind : '${address == active ? "相同" : "不同"}$kind';
    counts[label] = (counts[label] ?? 0) + 1;
  }
  return counts.isEmpty ? '无地址' :
      counts.entries.map((e) => '${e.key}${e.value}').join('/');
}

String alternateTrack(String selected, Iterable<String> urls, int now) {
  final host = Uri.tryParse(selected)?.host;
  String? sameHost;
  for (final url in defaultMediaCandidates(urls, now)) {
    if (url == selected) continue;
    if (Uri.parse(url).host != host) return url;
    sameHost ??= url;
  }
  return sameHost ?? selected;
}
