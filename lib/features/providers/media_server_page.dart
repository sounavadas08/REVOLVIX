import '../../design_system/liquid_glass.dart';

import 'package:material_ui/material_ui.dart';

import 'online_search_controller.dart';
import 'opensubsonic_provider.dart';

class MediaServerPage extends StatefulWidget {
  const MediaServerPage({super.key, required this.search});

  final OnlineSearchController search;

  @override
  State<MediaServerPage> createState() => _MediaServerPageState();
}

class _MediaServerPageState extends State<MediaServerPage> {
  final _form = GlobalKey<FormState>();
  final _url = TextEditingController();
  final _username = TextEditingController();
  final _secret = TextEditingController();
  bool _useApiKey = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    final existing = widget.search.openSubsonic?.config;
    if (existing != null) {
      _url.text = existing.origin.toString();
      _username.text = existing.username;
      _useApiKey = existing.useApiKey;
    }
  }

  Future<void> _connect() async {
    if (!_form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _status = null);
    final OpenSubsonicConfig config;
    try {
      config = OpenSubsonicConfig.parse(
        url: _url.text,
        username: _username.text,
        secret: _secret.text,
        useApiKey: _useApiKey,
      );
    } on FormatException catch (error) {
      setState(() => _status = error.message);
      return;
    }
    final ok = await widget.search.connectOpenSubsonic(config);
    if (!mounted) return;
    if (ok) {
      _secret.clear();
      setState(() => _status = 'Connected and verified.');
    } else {
      setState(() => _status = widget.search.serverError);
    }
  }

  Future<void> _disconnect() async {
    await widget.search.disconnectOpenSubsonic();
    if (!mounted) return;
    setState(() => _status = 'Disconnected from personal media server.');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Personal media server')),
    body: LiquidGlassContainer(
      radius: 0,
      child: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListenableBuilder(
              listenable: widget.search,
              builder: (context, _) {
                final provider = widget.search.openSubsonic;
                final busy = widget.search.serverBusy;
                return ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    const Text(
                      'Connect a personal OpenSubsonic or Navidrome server to search, stream, and download authorized tracks offline. Remote servers require HTTPS.',
                    ),
                    const SizedBox(height: 18),
                    if (provider != null) ...[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.dns_outlined),
                        title: Text(provider.config.origin.host),
                        subtitle: Text(
                          [
                            if (provider.capabilities.streamRole) 'Streaming',
                            if (provider.capabilities.downloadRole)
                              'Offline downloads',
                            if (provider.capabilities.supportsApiKey) 'API key',
                          ].join(' · '),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: busy ? null : _disconnect,
                        child: const Text('Disconnect server'),
                      ),
                      const Divider(height: 32),
                    ],
                    Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _url,
                            readOnly: busy,
                            decoration: const InputDecoration(
                              labelText: 'Server URL',
                              hintText: 'https://music.example.com',
                            ),
                            keyboardType: TextInputType.url,
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              return text.startsWith('https://') ||
                                      text.startsWith('http://127.0.0.1') ||
                                      text.startsWith('http://localhost')
                                  ? null
                                  : 'Use https:// for remote servers.';
                            },
                          ),
                          const SizedBox(height: 12),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Use OpenSubsonic API key'),
                            value: _useApiKey,
                            onChanged: busy
                                ? null
                                : (value) => setState(() => _useApiKey = value),
                          ),
                          if (!_useApiKey) ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _username,
                              readOnly: busy,
                              decoration: const InputDecoration(
                                labelText: 'Username',
                              ),
                              validator: (value) =>
                                  value?.trim().isNotEmpty == true
                                  ? null
                                  : 'Enter your username.',
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _secret,
                            readOnly: busy,
                            obscureText: true,
                            enableSuggestions: false,
                            autocorrect: false,
                            decoration: InputDecoration(
                              labelText: _useApiKey ? 'API key' : 'Password',
                            ),
                            validator: (value) => value?.isNotEmpty == true
                                ? null
                                : 'Enter your ${_useApiKey ? 'API key' : 'password'}.',
                            onFieldSubmitted: (_) => _connect(),
                          ),
                          const SizedBox(height: 18),
                          FilledButton(
                            onPressed: busy ? null : _connect,
                            child: Text(
                              busy ? 'Connecting…' : 'Connect & verify',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_status case final message?)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(message),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _secret.dispose();
    super.dispose();
  }
}
