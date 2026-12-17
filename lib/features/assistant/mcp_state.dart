import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../services/mcp/mcp_server.dart';
import '../about/about_dialog.dart' show packageInfoProvider;
import 'ai_prefs.dart';
import 'assistant_tools.dart';

enum McpPhase { off, starting, running, failed }

@immutable
class McpState {
  const McpState(this.phase, {this.client = ''});

  final McpPhase phase;

  /// The program that asked last ('' = none yet).
  final String client;

  @override
  bool operator ==(Object other) => other is McpState && phase == other.phase && client == other.client;

  @override
  int get hashCode => Object.hash(phase, client);
}

final mcpServerProvider = NotifierProvider<McpServerNotifier, McpState>(McpServerNotifier.new);

/// Runs the MCP server while it is switched on, on the chosen port.
class McpServerNotifier extends Notifier<McpState> {
  /// The server before this one is closed when this completes: the port is
  /// free again only then.
  Future<void> _before = Future.value();

  @override
  McpState build() {
    final (on, port, token) = ref.watch(aiPrefsProvider.select((p) => (p.mcpOn, p.mcpPort, p.mcpToken)));
    if (!on || token.isEmpty) return const McpState(McpPhase.off);
    var wanted = true;
    final free = _before;
    final started = _start(port, token, free, () => wanted);
    ref.onDispose(() {
      wanted = false;
      _before = started.then((server) => server?.close());
    });
    return const McpState(McpPhase.starting);
  }

  Future<McpServer?> _start(int port, String token, Future<void> free, bool Function() wanted) async {
    await free;
    if (!wanted()) return null;
    final tools = ref.read(assistantToolsProvider);
    // Clients show these names in their own interface, which is mostly
    // English.
    final l = lookupL10n(const Locale('en'));
    var version = '1.0.0';
    try {
      version = (await ref.read(packageInfoProvider.future)).version;
    } on Object {
      // Only a name for the client's log.
    }
    if (!wanted()) return null;
    try {
      final server = await McpServer.start(
        port: port,
        token: token,
        version: version,
        instructions: assistantGuide,
        tools: [
          for (final s in tools.specs)
            McpTool(
              s,
              title: tools.titleOf(s.name, l),
              readOnly: s.name.startsWith('get_'),
              destructive: s.name == 'delete_items' || s.name == 'clear_song',
            ),
        ],
        call: (name, arguments, cancel) => tools.call(name, arguments, cancel: cancel),
        onClient: (name) {
          if (wanted() && ref.mounted) state = McpState(McpPhase.running, client: name);
        },
      );
      if (wanted() && ref.mounted) state = const McpState(McpPhase.running);
      return server;
    } on SocketException {
      if (wanted() && ref.mounted) state = const McpState(McpPhase.failed);
      return null;
    }
  }
}

/// Programs the setup can be copied for.
enum McpClient {
  claudeCode('Claude Code'),
  codex('Codex', file: '~/.codex/config.toml'),
  geminiCli('Gemini CLI', file: '~/.gemini/settings.json'),

  /// Any other: the form most programs read.
  other('');

  const McpClient(this.label, {this.file = ''});

  final String label;

  /// Where its setup is pasted; '' for a command or an unknown place.
  final String file;
}

/// What makes [client] connect to this app. It contains the secret.
String mcpSetup(McpClient client, {required int port, required String token}) {
  final url = '${McpServer.addressFor(port)}';
  const name = McpServer.serverName;
  final auth = 'Bearer $token';
  const pretty = JsonEncoder.withIndent('  ');
  return switch (client) {
    McpClient.claudeCode => 'claude mcp add --transport http $name $url --header "Authorization: $auth"',
    McpClient.codex => '[mcp_servers.$name]\nurl = "$url"\nhttp_headers = { "Authorization" = "$auth" }\n',
    McpClient.geminiCli => pretty.convert({
      'mcpServers': {
        name: {
          'httpUrl': url,
          'headers': {'Authorization': auth},
        },
      },
    }),
    McpClient.other => pretty.convert({
      'mcpServers': {
        name: {
          'type': 'http',
          'url': url,
          'headers': {'Authorization': auth},
        },
      },
    }),
  };
}
