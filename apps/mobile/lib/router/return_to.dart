/// Carries "where the grown-up was actually headed" through the PIN, account
/// and paywall gates.
library;

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Query parameter holding the post-unlock destination.
const String returnToParam = 'from';

/// `/parent/unlock` + the place the family was trying to reach.
String gateWithReturn(String gatePath, String intended) {
  if (!_isSafe(intended)) return gatePath;
  final base = Uri.parse(gatePath);
  return base.replace(
    queryParameters: {
      ...base.queryParameters,
      returnToParam: intended,
    },
  ).toString();
}

/// The location currently on screen — use it as the return target when sending
/// a grown-up off to unlock something.
String hereLocation(BuildContext context) =>
    GoRouterState.of(context).uri.toString();

/// The validated destination on the current route, or null.
String? returnTo(BuildContext context) =>
    _clean(GoRouterState.of(context).uri.queryParameters[returnToParam]);

/// The validated destination carried by [state], or null.
String? returnToOf(GoRouterState state) =>
    _clean(state.uri.queryParameters[returnToParam]);

String? _clean(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  return _isSafe(raw) ? raw : null;
}

/// True when [location] targets an adult-only route guarded by the Parent Zone
/// PIN/password gate. Returning to any non-adult route locks the Parent Zone
/// automatically so handing the tablet back to the child never leaks privileges.
bool isAdultGuardedLocation(String location) {
  final path = Uri.tryParse(location)?.path ?? location;
  return path.startsWith('/parent') ||
      path == '/paywall' ||
      path == '/credits' ||
      path == '/classroom' ||
      path == '/profiles/add' ||
      path.startsWith('/account');
}

/// Strict in-app relative path validation: blocks external schemes, authorities,
/// backslash host-confusion (`/\evil.example`), control characters, and gate/recovery loops.
bool _isSafe(String location) {
  if (location.length > 512) return false;
  if (!location.startsWith('/') || location.startsWith('//')) return false;
  if (location.contains('\\') || RegExp(r'[\x00-\x1F\x7F]').hasMatch(location)) {
    return false;
  }
  final uri = Uri.tryParse(location);
  if (uri == null || uri.hasScheme || uri.hasAuthority || uri.host.isNotEmpty) {
    return false;
  }
  final path = uri.path;
  if (!path.startsWith('/')) return false;
  if (path.startsWith('/parent/unlock') ||
      path.startsWith('/login') ||
      path.startsWith('/onboarding') ||
      path.startsWith('/pin-reset') ||
      path.startsWith('/password-reset') ||
      path == '/welcome') {
    return false;
  }
  return true;
}
