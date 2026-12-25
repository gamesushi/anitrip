import 'dart:async';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import '../plan/pilgrimage_models.dart';
import '../plan/pilgrimage_plan_controller.dart';
import '../submissions/my_submissions_screen.dart';
import '../submissions/submission_store.dart';
import 'account_controller.dart';
import 'supabase_api.dart';

/// Sign in with an emailed code; once signed in, the nickname, favourite
/// sync, submissions, sign-out and account deletion.
class AccountScreen extends StatefulWidget {
  const AccountScreen({
    required this.controller,
    required this.settings,
    this.account,
    this.submissions,
    super.key,
  });

  final PilgrimagePlanController controller;
  final AppSettings settings;
  final AccountController? account;
  final SubmissionStore? submissions;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  late final AccountController _account =
      widget.account ?? AccountController.instance;
  late final SubmissionStore _submissions =
      widget.submissions ?? SubmissionStore.instance;
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _codeSent = false;

  @override
  void initState() {
    super.initState();
    _account.addListener(_changed);
    unawaited(_account.ensureLoaded());
  }

  @override
  void dispose() {
    _account.removeListener(_changed);
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _errorText(Object error) {
    final l10n = AppLocalizations.of(context)!;
    if (error is BackendException && error.offline) return l10n.accountOffline;
    return l10n.accountError('$error');
  }

  Future<void> _sendCode() async {
    final l10n = AppLocalizations.of(context)!;
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _toast(l10n.accountInvalidEmail);
      return;
    }
    try {
      await _account.sendCode(email);
      setState(() => _codeSent = true);
      _toast(l10n.accountCodeSent(email));
    } catch (error) {
      _toast(_errorText(error));
    }
  }

  Future<void> _verify() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await _account.verifyCode(_email.text, _code.text);
      _code.clear();
      setState(() => _codeSent = false);
      _toast(l10n.accountSignedIn);
      unawaited(_submissions.sendQueued());
    } catch (error) {
      _toast(_errorText(error));
    }
  }

  Future<void> _editNickname() async {
    final l10n = AppLocalizations.of(context)!;
    final input = TextEditingController(text: _account.nickname ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.accountNickname),
        content: TextField(
          controller: input,
          autofocus: true,
          maxLength: 24,
          decoration: InputDecoration(hintText: l10n.accountNicknameHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(input.text),
            child: Text(l10n.accountSave),
          ),
        ],
      ),
    );
    input.dispose();
    if (value == null || value.trim().isEmpty) return;
    try {
      await _account.setNickname(value);
    } catch (error) {
      _toast(_errorText(error));
    }
  }

  Future<void> _sync() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await _account.syncFavorites();
      _toast(l10n.accountSynced);
    } catch (error) {
      _toast(_errorText(error));
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.accountDeleteTitle),
        content: Text(l10n.accountDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.accountDeleteConfirm),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _account.deleteAccount();
      _toast(l10n.accountDeleted);
    } catch (error) {
      _toast(_errorText(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(l10n.accountTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (!_account.isConfigured)
            _Note(
              key: const ValueKey('account-not-configured'),
              text: l10n.accountNotConfigured,
            )
          else if (_account.isSignedIn)
            ..._signedIn(l10n)
          else
            ..._signIn(l10n),
          const SizedBox(height: 16),
          ListTile(
            key: const ValueKey('account-my-submissions'),
            tileColor: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            leading: const Icon(Icons.add_location_alt_outlined),
            title: Text(l10n.submissionsTitle),
            subtitle: Text(l10n.submissionsSubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MySubmissionsScreen(
                  controller: widget.controller,
                  settings: widget.settings,
                  store: _submissions,
                  account: _account,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _signIn(AppLocalizations l10n) => [
    Text(
      l10n.accountSignInIntro,
      style: const TextStyle(color: AppColors.textSecondary),
    ),
    const SizedBox(height: 16),
    TextField(
      key: const ValueKey('account-email'),
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      decoration: InputDecoration(
        labelText: l10n.accountEmail,
        border: const OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 12),
    if (_codeSent) ...[
      TextField(
        key: const ValueKey('account-code'),
        controller: _code,
        keyboardType: TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        maxLength: 8,
        decoration: InputDecoration(
          labelText: l10n.accountCode,
          border: const OutlineInputBorder(),
        ),
      ),
      FilledButton(
        key: const ValueKey('account-verify'),
        onPressed: _account.busy ? null : _verify,
        child: Text(l10n.accountSignIn),
      ),
      TextButton(
        onPressed: _account.busy ? null : _sendCode,
        child: Text(l10n.accountResend),
      ),
    ] else
      FilledButton(
        key: const ValueKey('account-send-code'),
        onPressed: _account.busy ? null : _sendCode,
        child: Text(l10n.accountSendCode),
      ),
  ];

  List<Widget> _signedIn(AppLocalizations l10n) {
    final synced = _account.lastSyncedAt;
    return [
      Card(
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: AppColors.accent,
            child: Text(
              (_account.nickname?.isNotEmpty == true
                      ? _account.nickname!
                      : _account.email ?? '?')
                  .characters
                  .first
                  .toUpperCase(),
              style: const TextStyle(color: Colors.white),
            ),
          ),
          title: Text(_account.nickname ?? l10n.accountNoNickname),
          subtitle: Text(_account.email ?? ''),
          trailing: IconButton(
            tooltip: l10n.accountNickname,
            icon: const Icon(Icons.edit_outlined),
            onPressed: _account.busy ? null : _editNickname,
          ),
        ),
      ),
      const SizedBox(height: 8),
      ListTile(
        key: const ValueKey('account-sync'),
        leading: const Icon(Icons.sync),
        title: Text(l10n.accountSyncFavorites),
        subtitle: synced == null
            ? Text(l10n.accountSyncHint)
            : Text(
                l10n.accountLastSynced(
                  TimeOfDay.fromDateTime(synced).format(context),
                ),
              ),
        onTap: _account.busy ? null : _sync,
      ),
      ListTile(
        leading: const Icon(Icons.logout),
        title: Text(l10n.accountSignOut),
        onTap: _account.busy ? null : () => _account.signOut(),
      ),
      ListTile(
        leading: const Icon(Icons.delete_forever_outlined, color: Colors.red),
        title: Text(
          l10n.accountDeleteTitle,
          style: const TextStyle(color: Colors.red),
        ),
        onTap: _account.busy ? null : _delete,
      ),
    ];
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: const TextStyle(color: AppColors.textSecondary)),
    );
  }
}
