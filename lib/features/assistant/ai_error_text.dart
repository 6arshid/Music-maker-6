import '../../l10n/app_localizations.dart';
import '../../services/ai/ai_client.dart';

/// What went wrong, in the UI language; the service's own words are kept
/// as they came.
String aiErrorText(L10n l, AiException e, {required String service}) {
  final said = e.message.isEmpty ? (e.status > 0 ? 'HTTP ${e.status}' : '—') : e.message;
  return switch (e.kind) {
    AiErrorKind.offline => l.aiErrOffline(service),
    AiErrorKind.unauthorized => l.aiErrKey(service),
    AiErrorKind.noCredit => l.aiErrCredit(service),
    AiErrorKind.busy => l.aiErrBusy(service),
    AiErrorKind.rejected => l.aiErrRejected(service, said),
    AiErrorKind.timeout => l.aiErrTimeout(service),
    AiErrorKind.server => l.aiErrServer(service, said),
    AiErrorKind.cancelled => l.aiStopped,
  };
}
