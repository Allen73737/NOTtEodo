import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import 'crash_reporter.dart';

/// Turns any failure into a calm sentence a person can read.
///
/// Nobody using the app ever sees a raw exception, a stack trace or a server code.
/// Messages the app wrote on purpose (a `StateError` such as "Wrong PIN", or a
/// sign-in message like "Invalid login credentials") are kept. Lost connections get
/// an offline note. Anything else gets [fallback] (a gentle excuse) and the real cause
/// is sent to the admins' crash reports.
String friendlyError(
  Object e, {
  String fallback = 'That took longer than expected. Please try again in a moment.',
  String source = 'friendly_error',
  StackTrace? stack,
}) {
  final text = e.toString();
  if (_offline(e, text)) {
    return 'You seem to be offline. Everything is safe here, so try again once you are connected.';
  }
  if (e is TimeoutException) return 'The connection is slow right now. Please try again in a moment.';
  if (e is AuthException && _readable(e.message)) return e.message;
  if (e is StateError && _readable(e.message)) return e.message;
  try {
    CrashReporter().record(e, stack ?? StackTrace.current, source: source);
  } catch (_) {}
  return fallback;
}

bool _offline(Object e, String text) {
  final t = text.toLowerCase();
  return t.contains('socketexception') ||
      t.contains('failed host lookup') ||
      t.contains('network is unreachable') ||
      t.contains('connection refused') ||
      t.contains('connection closed') ||
      t.contains('clientexception') ||
      t.contains('xmlhttprequest error');
}

/// A message written for people: short, and none of the tell-tale signs of code.
bool _readable(String m) {
  final t = m.trim();
  if (t.isEmpty || t.length > 180) return false;
  const tells = [
    'exception', 'error:', 'null', 'instance of', 'typeerror', 'stack', '#0', 'dart:', 'package:',
    'postgrest', 'pgrst', 'statuscode', 'status code', 'jwt', 'sql', '{', '}', '<', '>', '_',
  ];
  final lower = t.toLowerCase();
  return !tells.any(lower.contains);
}
