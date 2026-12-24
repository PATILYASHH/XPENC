import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connector/auth/supabase_auth_api.dart';
import '../../core/connector/clouds/cloud_store.dart';
import '../../core/connector/clouds/exocloud_crypto.dart';
import '../../core/connector/clouds/github_store.dart' show connectorRepo;
import '../../core/l10n/l10n.dart';
import '../../core/widgets/app_surfaces.dart';
import 'connector_controller.dart';

/// Signs in to [cloud]. Google and GitHub leave the page; ExoCloud first
/// asks which account it is, since any Connector sign-in will do.
Future<void> signInTo(BuildContext context, WidgetRef ref, Cloud cloud) async {
  final controller = ref.read(connectorProvider.notifier);
  switch (cloud) {
    case Cloud.github:
      controller.connect(cloud, LoginProvider.github);
    case Cloud.googleDrive:
      controller.connect(cloud, LoginProvider.google);
    case Cloud.exoCloud:
      await showAppDialog<void>(
        context: context,
        builder: (_) => const _ExoCloudSignIn(),
      );
  }
}

/// Nothing connected yet: the three places backups can go.
class CloudPicker extends ConsumerWidget {
  const CloudPicker({super.key, required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.45,
    );
    Widget choice(Cloud cloud, IconData icon, String about) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: AppListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 8,
          ),
          leading: AppIcon(icon),
          title: Text(cloud.label),
          subtitle: Text(about, style: muted),
          trailing: const AppIcon(Icons.chevron_right_rounded),
          onTap: enabled ? () => signInTo(context, ref, cloud) : null,
        ),
      ),
    );
    Widget point(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: muted)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        choice(
          Cloud.exoCloud,
          Icons.cloud_outlined,
          tr(
            'Kept by ExoSynk Labs, encrypted in this browser so only you can '
            'read it. The newest 10 backups, up to 10 MB each.',
          ),
        ),
        choice(
          Cloud.googleDrive,
          Icons.add_to_drive_rounded,
          tr(
            'A folder in your own Google Drive. XPENC sees only the files '
            'Connector made. In a browser, Google asks you to sign in again '
            'about every hour.',
          ),
        ),
        choice(
          Cloud.github,
          Icons.code_rounded,
          tr(
            'A private repository of yours, {0}, with every backup in its '
            'history. Asks for access to your repositories, to create and '
            'update that one.',
            [connectorRepo],
          ),
        ),
        point(
          Icons.wifi_off_rounded,
          tr('Off now: XPENC web talks to nothing but xpenc.in.'),
        ),
        point(
          Icons.lock_outline_rounded,
          tr(
            'In Google Drive and GitHub your backup is the same JSON file '
            'XPENC makes. If your phones encrypt their backups, this browser '
            "locks its uploads the same way; otherwise they aren't encrypted "
            'there.',
          ),
        ),
      ],
    );
  }
}

/// ExoCloud belongs to the Connector account, so it takes any of that
/// account's sign-ins: Google, GitHub (without asking for repositories), or
/// a code by email.
class _ExoCloudSignIn extends ConsumerStatefulWidget {
  const _ExoCloudSignIn();

  @override
  ConsumerState<_ExoCloudSignIn> createState() => _ExoCloudSignInState();
}

class _ExoCloudSignInState extends ConsumerState<_ExoCloudSignIn> {
  final _email = TextEditingController();
  final _code = TextEditingController();

  /// Where the code went; null until it's sent.
  String? _sentTo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ConnectorAuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = tr("Couldn't reach {0}. Check your connection.", [
            Cloud.exoCloud.label,
          ]),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _continue() => _run(() async {
    final controller = ref.read(connectorProvider.notifier);
    final sentTo = _sentTo;
    if (sentTo == null) {
      final email = _email.text.trim();
      if (!email.contains('@')) {
        throw ConnectorAuthException(tr('Enter your email address.'));
      }
      await controller.sendEmailCode(email);
      if (mounted) setState(() => _sentTo = email);
      return;
    }
    await controller.signInWithEmailCode(sentTo, _code.text.trim());
    if (mounted) Navigator.of(context).pop();
  });

  @override
  Widget build(BuildContext context) {
    final sentTo = _sentTo;
    void leaveFor(LoginProvider provider) =>
        ref.read(connectorProvider.notifier).connect(Cloud.exoCloud, provider);
    return AlertDialog(
      title: const Tr('Sign in to ExoCloud'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Tr(
              'Sign in the way you do in the Connector app on your phone, so '
              "it's the same account.",
            ),
            const SizedBox(height: 16),
            if (sentTo == null) ...[
              OutlinedButton(
                onPressed: _busy ? null : () => leaveFor(LoginProvider.google),
                child: const Tr('Continue with Google'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : () => leaveFor(LoginProvider.github),
                child: const Tr('Continue with GitHub'),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('exo-email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(
                  labelText: tr('Or your email address'),
                ),
                onSubmitted: (_) => _continue(),
              ),
            ] else ...[
              Text(tr('Enter the code sent to {0}.', [sentTo])),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('exo-code'),
                controller: _code,
                autofocus: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: InputDecoration(labelText: tr('Code')),
                onSubmitted: (_) => _continue(),
              ),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Tr('Cancel'),
        ),
        TextButton(
          onPressed: _busy ? null : _continue,
          child: Text(sentTo == null ? tr('Email me a code') : tr('Sign in')),
        ),
      ],
    );
  }
}

/// Signed in to ExoCloud, without its key on this browser: the account's
/// first device makes one, every later one types the recovery key in.
class ExoCloudKeySetup extends ConsumerWidget {
  const ExoCloudKeySetup({super.key, required this.view});

  final ConnectorView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(connectorProvider.notifier);
    final account = view.exoAccount;
    final phonesUse = account?.phonesUse;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (account != null)
          AppCard(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: account.keyCheck == null
                  ? _NewKey(busy: view.busy, login: view.state.login!)
                  : const _EnterKey(),
            ),
          )
        else if (view.busy)
          const Center(child: CircularProgressIndicator())
        else
          OutlinedButton(
            onPressed: controller.loadExoAccount,
            child: const Tr('Try again'),
          ),
        if (phonesUse != null && phonesUse != Cloud.exoCloud) ...[
          const SizedBox(height: 12),
          Text(
            tr(
              'Your phones back up to {0}, so they and this browser won\'t see '
              'each other\'s backups. Connect {0} here instead, or switch the '
              'Connector app to ExoCloud.',
              [phonesUse.label],
            ),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: view.busy ? null : controller.disconnect,
            child: const Tr('Use a different account'),
          ),
        ),
      ],
    );
  }
}

class _NewKey extends ConsumerStatefulWidget {
  const _NewKey({required this.busy, required this.login});

  final bool busy;
  final String login;

  @override
  ConsumerState<_NewKey> createState() => _NewKeyState();
}

class _NewKeyState extends ConsumerState<_NewKey> {
  final _key = ExoCloudCrypto.newKey();
  bool _saved = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Tr(
        'Save your recovery key',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      const Tr(
        'Your backups are locked in this browser before they reach ExoCloud, '
        "so not even ExoSynk can read them. You'll need this key to open them "
        'on your phone or another browser. Nobody can recover it for you, so '
        'keep it in a password manager or somewhere safe.',
      ),
      const SizedBox(height: 8),
      Text(
        tr(
          'Already using ExoCloud on your phone? Then {0} is a different '
          'account: go back and sign in the way your phone does.',
          [widget.login],
        ),
      ),
      const SizedBox(height: 16),
      _RecoveryKey(ExoCloudCrypto.toRecoveryKey(_key)),
      CheckboxListTile(
        value: _saved,
        onChanged: (v) => setState(() => _saved = v ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        title: const Tr("I've saved my recovery key"),
      ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: _saved && !widget.busy
            ? () => ref.read(connectorProvider.notifier).useNewExoKey(_key)
            : null,
        child: const Tr('Turn on ExoCloud'),
      ),
    ],
  );
}

class _EnterKey extends ConsumerStatefulWidget {
  const _EnterKey();

  @override
  ConsumerState<_EnterKey> createState() => _EnterKeyState();
}

class _EnterKeyState extends ConsumerState<_EnterKey> {
  final _typed = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _unlock() {
    final error = ref
        .read(connectorProvider.notifier)
        .enterRecoveryKey(_typed.text);
    if (mounted) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Tr(
        'Enter your recovery key',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      const Tr(
        'Your ExoCloud backups are encrypted. Type the recovery key you saved '
        'when you set ExoCloud up. On your phone, the Connector app shows it '
        'in Settings.',
      ),
      const SizedBox(height: 16),
      TextField(
        key: const ValueKey('exo-recovery-key'),
        controller: _typed,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          hintText: 'XXXX-XXXX-XXXX-…',
          errorText: _error,
          errorMaxLines: 3,
        ),
        onSubmitted: (_) => _unlock(),
      ),
      const SizedBox(height: 16),
      FilledButton(onPressed: _unlock, child: const Tr('Unlock ExoCloud')),
    ],
  );
}

/// This browser's recovery key again; [exoKey] is as stored, base64.
Future<void> showRecoveryKey(BuildContext context, String exoKey) =>
    showAppDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Tr('Your recovery key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Tr(
              'Anyone with this key and your account can read your ExoCloud '
              'backups. Keep it private.',
            ),
            const SizedBox(height: 16),
            _RecoveryKey(ExoCloudCrypto.toRecoveryKey(base64Decode(exoKey))),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Tr('Done'),
          ),
        ],
      ),
    );

class _RecoveryKey extends StatefulWidget {
  const _RecoveryKey(this.text);

  final String text;

  @override
  State<_RecoveryKey> createState() => _RecoveryKeyState();
}

class _RecoveryKeyState extends State<_RecoveryKey> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SelectableText(
        widget.text,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontFamily: 'monospace',
          letterSpacing: 1.5,
          height: 1.6,
        ),
      ),
      const SizedBox(height: 8),
      TextButton.icon(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: widget.text));
          if (mounted) setState(() => _copied = true);
        },
        icon: AppIcon(_copied ? Icons.check_rounded : Icons.copy_outlined),
        label: Text(_copied ? tr('Copied') : tr('Copy')),
      ),
    ],
  );
}
