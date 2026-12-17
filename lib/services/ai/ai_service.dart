/// The AI services the app can work with. Each has its own API key, which
/// the user gets from the service itself.
///
/// The names are saved in the settings: do not rename them.
enum AiService {
  claude(
    label: 'Claude',
    maker: 'Anthropic',
    api: 'https://api.anthropic.com',
    keyPage: 'https://platform.claude.com/settings/keys',
    defaultModel: 'claude-opus-5-5',
  ),
  chatgpt(
    label: 'ChatGPT',
    maker: 'OpenAI',
    api: 'https://api.openai.com',
    keyPage: 'https://platform.openai.com/api-keys',
    defaultModel: 'gpt-6.2-sol',
    speaks: true,
  ),
  gemini(
    label: 'Gemini',
    maker: 'Google',
    api: 'https://generativelanguage.googleapis.com',
    keyPage: 'https://aistudio.google.com/apikey',
    defaultModel: 'gemini-4-hydrogen',
    speaks: true,
  ),
  grok(
    label: 'Grok',
    maker: 'xAI',
    api: 'https://api.x.ai',
    keyPage: 'https://console.x.ai',
    defaultModel: 'grok-4.7',
    speaks: true,
  ),
  deepseek(
    label: 'DeepSeek',
    maker: 'DeepSeek',
    api: 'https://api.deepseek.com',
    keyPage: 'https://platform.deepseek.com/api_keys',
    defaultModel: 'deepseek-v4-pro',
  ),

  /// Speaks, sings and makes sounds, but has no model to talk with.
  elevenlabs(
    label: 'ElevenLabs',
    maker: 'ElevenLabs',
    api: 'https://api.elevenlabs.io',
    keyPage: 'https://elevenlabs.io/app/developers/api-keys',
    defaultModel: 'eleven_v4',
    chats: false,
    speaks: true,
  );

  const AiService({
    required this.label,
    required this.maker,
    required this.api,
    required this.keyPage,
    required this.defaultModel,
    this.chats = true,
    this.speaks = false,
  });

  /// The name people know it by (the same in every language).
  final String label;
  final String maker;

  /// Where its API is.
  final String api;

  /// Where its keys are made.
  final String keyPage;

  /// Used until another one is chosen.
  final String defaultModel;

  /// It has models the assistant can work with.
  final bool chats;

  /// It also has voices for narration.
  final bool speaks;
}
