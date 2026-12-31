import 'package:flutter/widgets.dart';

/// Launcher links are commands from a closed vocabulary, never arbitrary
/// Bilibili routes, URLs, account IDs or arguments supplied by a caller.
enum PixelShortcut {
  search,
  following,
  history,
  favorites;

  static const scheme = 'pilipixel-shortcut';

  static PixelShortcut? parse(Uri uri) {
    for (final item in values) {
      if (uri.toString() == '$scheme://${item.name}') return item;
    }
    return null;
  }

  /// A null destination keeps the current task intact. The root destination
  /// means switch the *existing* navigation tab, never push a second copy.
  String? target({
    required bool signedIn,
    required bool hasFollowingTab,
    required Iterable<String> routes,
  }) {
    if (routes.any((path) => path == '/videoV' || path == '/liveRoom')) {
      return null;
    }
    if (this != PixelShortcut.search && !signedIn) return '/loginPage';
    return switch (this) {
      .search => '/search',
      .following => hasFollowingTab ? '/' : '/dynamics',
      .history => '/history',
      .favorites => '/fav',
    };
  }
}

/// A launcher-created page may be above another shortcut's destination.
/// Never close a login flow or discard a draft to expose that destination.
/// Explicit Back remains entirely under the page's control.
final class PixelShortcutPage {
  PixelShortcutPage._();

  static final _pages = Expando<PixelShortcutPage>();
  WeakReference<TextEditingController>? _search;

  static void opened(Route<dynamic> route) {
    _pages[route] = PixelShortcutPage._();
  }

  static void bindSearch(Route<dynamic>? route, TextEditingController field) {
    if (route != null) _pages[route]?._search = WeakReference(field);
  }

  static bool canDismiss(Route<dynamic> route) {
    final page = _pages[route];
    if (page == null) return false;
    return switch (route.settings.name?.split('?').first) {
      '/search' => page._search?.target?.text.isEmpty == true,
      '/history' || '/fav' || '/dynamics' => true,
      _ => false,
    };
  }
}

/// Wait for Flutter navigation and the root PageView to attach. A burst of
/// launcher events during cold start can only deliver the most recent one.
class PixelShortcutQueue with WidgetsBindingObserver {
  PixelShortcutQueue(this.open);

  final ValueChanged<PixelShortcut> open;
  PixelShortcut? _pending;
  bool _scheduled = false;

  void request(PixelShortcut item) {
    if (_pending == null) WidgetsBinding.instance.addObserver(this);
    _pending = item;
    _schedule();
  }

  void cancel() {
    if (_pending == null) return;
    WidgetsBinding.instance.removeObserver(this);
    _pending = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
    if (state == AppLifecycleState.detached) cancel();
  }

  void _schedule() {
    final binding = WidgetsBinding.instance;
    if (_scheduled || binding.lifecycleState != AppLifecycleState.resumed) return;
    _scheduled = true;
    binding.addPostFrameCallback((_) {
      _scheduled = false;
      final item = _pending;
      if (item == null || binding.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      cancel();
      open(item);
    });
    binding.ensureVisualUpdate();
  }
}
