import '../../design_system/liquid_glass.dart';

import 'package:material_ui/material_ui.dart';

import 'cloud_account.dart';
import 'library_sync.dart';
import 'sync_models.dart';

enum _AccountMode {
  signIn('Sign in'),
  create('Create account'),
  confirm('Confirm email'),
  requestReset('Send recovery email'),
  reset('Reset password');

  const _AccountMode(this.label);
  final String label;
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key, required this.account});

  final CloudAccount account;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  _AccountMode _mode = _AccountMode.signIn;

  CloudAccount get account => widget.account;

  void _changeMode(_AccountMode mode) {
    _password.clear();
    _code.clear();
    setState(() => _mode = mode);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final email = _email.text.trim();
    final password = _password.text;
    final code = _code.text.trim();
    final mode = _mode;
    final done = await switch (mode) {
      _AccountMode.signIn => account.signIn(email, password),
      _AccountMode.create => account.signUp(email, password),
      _AccountMode.confirm => account.confirmEmail(email, code),
      _AccountMode.requestReset => account.sendRecovery(email),
      _AccountMode.reset => account.resetPassword(email, code, password),
    };
    if (!mounted || !done) return;
    if (account.user != null) {
      Navigator.of(context).pop(true);
    } else if (mode == _AccountMode.create) {
      _changeMode(_AccountMode.confirm);
    } else if (mode == _AccountMode.requestReset) {
      _changeMode(_AccountMode.reset);
    }
  }

  Future<void> _resendCode() async {
    if (!_email.text.trim().contains('@')) {
      _form.currentState!.validate();
      return;
    }
    await account.sendConfirmation(_email.text.trim());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('REVOLVIX account')),
    body: LiquidGlassContainer(
      radius: 0,
      child: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListenableBuilder(
              listenable: Listenable.merge([account, account.sync]),
              builder: (context, _) => ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (account.awaitingPasswordReset)
                    _completeReset(context)
                  else if (account.user case final user?)
                    _signedIn(context, user.email)
                  else
                    _signedOut(context),
                  if (account.message case final message?)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Semantics(liveRegion: true, child: Text(message)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _signedOut(BuildContext context) {
    final needsCode =
        _mode == _AccountMode.confirm || _mode == _AccountMode.reset;
    final needsPassword =
        _mode != _AccountMode.confirm && _mode != _AccountMode.requestReset;
    return AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Use the same account on Windows and Android to restore your listening history and continue from your saved position.',
            ),
            const SizedBox(height: 22),
            TextFormField(
              controller: _email,
              readOnly: account.working,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              validator: (value) => value != null && value.trim().contains('@')
                  ? null
                  : 'Enter your email address.',
            ),
            if (_mode == _AccountMode.confirm) ...[
              const Text(
                'Open the confirmation link in your email to verify, then return to sign in — or paste the code or redirect link below.',
              ),
              const SizedBox(height: 14),
            ],
            if (needsCode) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _code,
                readOnly: account.working,
                decoration: const InputDecoration(
                  labelText: 'Code or link from email',
                  helperText: 'Accepts an email code or the redirect URL from your browser.',
                ),
                keyboardType: TextInputType.text,
                autofillHints: const [AutofillHints.oneTimeCode],
                validator: (value) {
                  final parsed = parseAuthVerificationInput(value ?? '');
                  return parsed.otp != null ||
                          parsed.uri != null ||
                          parsed.code != null
                      ? null
                      : 'Enter the code or paste the link from your email.';
                },
              ),
            ],
            if (needsPassword) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                readOnly: account.working,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: _mode == _AccountMode.reset
                      ? 'New password'
                      : 'Password',
                ),
                autofillHints: [
                  _mode == _AccountMode.signIn
                      ? AutofillHints.password
                      : AutofillHints.newPassword,
                ],
                validator: (value) =>
                    value?.isNotEmpty == true ? null : 'Enter your password.',
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: account.working ? null : _submit,
              child: Text(account.working ? 'Please wait…' : _mode.label),
            ),
            if (_mode == _AccountMode.signIn) ...[
              TextButton(
                onPressed: account.working
                    ? null
                    : () => _changeMode(_AccountMode.create),
                child: const Text('Create an account'),
              ),
              TextButton(
                onPressed: account.working
                    ? null
                    : () => _changeMode(_AccountMode.confirm),
                child: const Text('Confirm with code or link'),
              ),
              TextButton(
                onPressed: account.working
                    ? null
                    : () => _changeMode(_AccountMode.requestReset),
                child: const Text('Forgot password?'),
              ),
            ] else
              TextButton(
                onPressed: account.working
                    ? null
                    : () => _changeMode(_AccountMode.signIn),
                child: const Text('Back to sign in'),
              ),
            if (_mode == _AccountMode.confirm) ...[
              TextButton(
                onPressed: account.working
                    ? null
                    : () => _changeMode(_AccountMode.signIn),
                child: const Text('I already clicked the link — Sign in'),
              ),
              TextButton(
                onPressed: account.working ? null : _resendCode,
                child: const Text('Resend confirmation email'),
              ),
            ],
            if (_mode == _AccountMode.reset)
              TextButton(
                onPressed: account.working
                    ? null
                    : () => _changeMode(_AccountMode.requestReset),
                child: const Text('Request a new reset email'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _completeReset(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Choose a new password for your REVOLVIX account.'),
        const SizedBox(height: 18),
        TextFormField(
          controller: _password,
          readOnly: account.working,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'New password'),
          autofillHints: const [AutofillHints.newPassword],
          validator: (value) =>
              value?.isNotEmpty == true ? null : 'Enter a new password.',
          onFieldSubmitted: (_) => _submitNewPassword(),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: account.working ? null : _submitNewPassword,
          child: Text(account.working ? 'Please wait…' : 'Update password'),
        ),
        TextButton(
          onPressed: account.working ? null : account.cancelPasswordReset,
          child: const Text('Cancel'),
        ),
      ],
    ),
  );

  Future<void> _submitNewPassword() async {
    if (!_form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final done = await account.completePasswordReset(_password.text);
    if (mounted && done) _password.clear();
  }

  Widget _signedIn(BuildContext context, String? email) {
    final sync = account.sync;
    final label = switch (sync.status) {
      SyncStatus.signedOut || SyncStatus.waiting => 'Connecting this device…',
      SyncStatus.syncing => 'Syncing…',
      SyncStatus.upToDate => 'Up to date',
      SyncStatus.offline => 'Sync is offline. It will retry automatically.',
      SyncStatus.conflict =>
        'Another device updated the same item. Its latest change was kept.',
      SyncStatus.revoked => 'This device was unlinked from sync.',
      SyncStatus.unavailable => 'The server could not provide library sync.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.account_circle_outlined),
          title: Text(email ?? 'Signed in'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.sync),
          title: Semantics(liveRegion: true, child: Text(label)),
          subtitle: sync.pending > 0
              ? Text('${sync.pending} changes waiting to sync')
              : null,
        ),
        if (sync.status == SyncStatus.revoked) ...[
          const Text('Sign out and sign in again before linking this device.'),
          TextButton(
            onPressed: () => _confirmRelink(context),
            child: const Text('Link as a new device'),
          ),
        ] else
          FilledButton.tonal(
            onPressed: sync.status == SyncStatus.syncing ? null : sync.refresh,
            child: const Text('Sync now'),
          ),
        TextButton(
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => _DevicesPage(sync: sync)),
          ),
          child: const Text('Connected devices'),
        ),
        TextButton(
          onPressed: account.working ? null : account.signOut,
          child: const Text('Sign out on this device'),
        ),
        if (account.user != null && !account.working) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              final exported = await account.exportAccountData();
              if (context.mounted) {
                if (exported != null) {
                  await showDialog<void>(
                    context: context,
                    builder: (dialog) => AlertDialog(
                      title: const Text('Account data'),
                      content: SingleChildScrollView(
                        child: SelectableText(exported),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialog),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  );
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('No account data to export')),
                  );
                }
              }
            },
            icon: const Icon(Icons.download),
            label: const Text('Export data'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Delete account?'),
                  content: const Text(
                    'This will permanently delete your REVOLVIX account and all sync data.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (!context.mounted || confirmed != true) return;
              final messenger = ScaffoldMessenger.of(context);
              final navigator = Navigator.of(context);
              final deleted = await account.deleteAccount();
              if (!context.mounted) return;
              if (deleted) {
                navigator.popUntil((route) => route.isFirst);
                messenger.showSnackBar(
                  const SnackBar(content: Text('Account deleted successfully')),
                );
              } else {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Could not delete account. Try again.'),
                  ),
                );
              }
            },
            icon: const Icon(Icons.delete),
            label: const Text('Delete account'),
          ),
        ],
      ],
    );
  }

  Future<void> _confirmRelink(BuildContext context) async {
    final pending = account.sync.pending;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Link as a new device?'),
        content: Text(
          pending > 0
              ? 'This will discard $pending unsent changes from the unlinked device.'
              : 'This registers the installation under a new device ID.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Link device'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final linked = await account.sync.registerAgain();
    if (context.mounted && !linked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not link this device. Sign in again and retry.'),
        ),
      );
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }
}

class _DevicesPage extends StatefulWidget {
  const _DevicesPage({required this.sync});

  final LibrarySync sync;

  @override
  State<_DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<_DevicesPage> {
  late Future<List<CloudDevice>> _items = widget.sync.devices();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Connected devices')),
    body: LiquidGlassContainer(
      radius: 0,
      child: FutureBuilder<List<CloudDevice>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(() => _items = widget.sync.devices()),
                child: const Text('Could not load devices. Retry'),
              ),
            );
          }
          final devices = snapshot.data;
          if (devices == null) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }
          if (devices.isEmpty) {
            return const Center(child: Text('No linked devices yet.'));
          }
          return ListView(
            children: [
              for (final device in devices)
                ListTile(
                  leading: Icon(
                    device.platform == 'windows'
                        ? Icons.desktop_windows
                        : Icons.smartphone,
                  ),
                  title: Text(device.label),
                  subtitle: Text(
                    device.id == widget.sync.deviceId
                        ? 'This device'
                        : device.revoked
                        ? 'Unlinked'
                        : 'Linked',
                  ),
                  trailing: device.revoked || device.id == widget.sync.deviceId
                      ? null
                      : IconButton(
                          tooltip: 'Unlink ${device.label}',
                          onPressed: () => _unlink(device),
                          icon: const Icon(Icons.link_off),
                        ),
                ),
            ],
          );
        },
      ),
    ),
  );

  Future<void> _unlink(CloudDevice device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Unlink ${device.label}?'),
        content: const Text(
          'This device will lose access to REVOLVIX library sync.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Unlink'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      await widget.sync.revoke(device);
      if (mounted) setState(() => _items = widget.sync.devices());
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not unlink this device. Try again.'),
          ),
        );
      }
    }
  }
}
