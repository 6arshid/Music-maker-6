import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../l10n/app_localizations.dart';
import '../../services/narration/cloud_voices.dart';
import 'narration_state.dart';

/// Keeps the speech service's status fresh while [child] is on screen.
class NarrationServiceWatch extends ConsumerStatefulWidget {
  const NarrationServiceWatch({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NarrationServiceWatch> createState() => _NarrationServiceWatchState();
}

class _NarrationServiceWatchState extends ConsumerState<NarrationServiceWatch> {
  late final NarrationServiceNotifier _service;
  bool _attached = false;

  @override
  void initState() {
    super.initState();
    _service = ref.read(narrationServiceProvider.notifier);
    // Asking changes the state, which a build may not do.
    Future.microtask(() {
      if (!mounted) return;
      _attached = true;
      _service.attach();
    });
  }

  @override
  void dispose() {
    if (_attached) _service.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Rebuilds once a second (elapsed times, countdowns).
class EverySecond extends StatefulWidget {
  const EverySecond({super.key, required this.builder});

  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<EverySecond> createState() => _EverySecondState();
}

class _EverySecondState extends State<EverySecond> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, DateTime.now());
}

enum NarrationTone { idle, busy, good, problem }

/// Text the app's own words are mixed with (addresses, versions, device
/// names): isolated, so it reads left to right inside Persian text.
String ltrPart(String text) => '\u2066$text\u2069';

/// The service's state in a few words, with the colour of its LED.
(String, NarrationTone) narrationStatusText(
  L10n l,
  AppSettings s,
  NarrationServiceView v,
  NarrationPrefs prefs,
  DateTime now,
) {
  if (v.launchStarted case final started?) {
    return (l.narrLaunching(s.uiDigits('${now.difference(started).inSeconds}')), NarrationTone.busy);
  }
  final status = v.status;
  if (status == null) return (l.narrChecking, NarrationTone.idle);
  if (prefs.cloud != null) {
    final name = ltrPart(prefs.serviceName);
    return switch (status.state) {
      NarrationServiceState.ready => (l.narrCloudReady(name), NarrationTone.good),
      NarrationServiceState.starting => (l.narrChecking, NarrationTone.busy),
      NarrationServiceState.denied when status.detail == CloudVoices.noKey => (
        l.narrCloudNoKey(name),
        NarrationTone.problem,
      ),
      NarrationServiceState.denied => (l.narrDenied, NarrationTone.problem),
      NarrationServiceState.offline => (l.narrCloudOffline(name), NarrationTone.problem),
    };
  }
  switch (status.state) {
    case NarrationServiceState.ready:
      final facts = [
        'VoiceStudio${status.version.isEmpty ? '' : ' ${status.version}'}',
        if (status.device.isNotEmpty) status.device,
      ].join(' · ');
      return ('${l.narrRunning} · ${ltrPart(facts)}', NarrationTone.good);
    case NarrationServiceState.starting:
      final step = status.detail;
      return (step.isEmpty ? l.narrStartingUp : '${l.narrStartingUp} · ${ltrPart(step)}', NarrationTone.busy);
    case NarrationServiceState.denied:
      return (l.narrDenied, NarrationTone.problem);
    case NarrationServiceState.offline:
      if (!prefs.isLocal) return (l.narrNoAnswer(ltrPart(narrationAddress(prefs))), NarrationTone.problem);
      if (v.install != null) return (l.narrInstalledOff, NarrationTone.idle);
      return (v.located ? l.narrNotInstalled : l.narrChecking, NarrationTone.idle);
  }
}

/// "192.168.1.20:3900" (without the scheme when it is plain http).
String narrationAddress(NarrationPrefs prefs) {
  final t = prefs.base.toString();
  return t.startsWith('http://') ? t.substring(7) : t;
}

/// The LED next to the status text.
class NarrationLed extends StatelessWidget {
  const NarrationLed(this.tone, {super.key});

  final NarrationTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: switch (tone) {
          NarrationTone.idle => c.text3,
          NarrationTone.busy => c.meterMid,
          NarrationTone.good => c.meterLow,
          NarrationTone.problem => c.record,
        },
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }
}

/// What went wrong with a take, in the UI language; the own words of the
/// [service] are kept as they came.
String narrationErrorText(L10n l, NarrationException e, {required String service}) {
  final said = ltrPart(e.message.isEmpty ? (e.status > 0 ? 'HTTP ${e.status}' : '—') : e.message);
  return switch (e.kind) {
    NarrationErrorKind.offline => l.narrErrOffline(service),
    NarrationErrorKind.unauthorized => l.narrErrUnauthorized(service),
    NarrationErrorKind.rejected => l.narrErrRejected(service, said),
    NarrationErrorKind.busy => l.narrErrBusy(service),
    NarrationErrorKind.timeout => l.narrErrTimeout(service),
    NarrationErrorKind.badAudio => l.narrErrBadAudio(service, said),
    NarrationErrorKind.server => l.narrErrServer(service, said),
    NarrationErrorKind.save => l.narrErrSave(said),
    NarrationErrorKind.cancelled => '',
  };
}
