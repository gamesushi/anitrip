import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../account/account_controller.dart';
import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import '../plan/pilgrimage_models.dart';
import '../plan/pilgrimage_plan_controller.dart';
import 'submission_store.dart';
import 'submit_spot_screen.dart';

/// The user's submissions with their state, and the button to add one.
class MySubmissionsScreen extends StatefulWidget {
  const MySubmissionsScreen({
    required this.controller,
    required this.settings,
    this.store,
    this.account,
    super.key,
  });

  final PilgrimagePlanController controller;
  final AppSettings settings;
  final SubmissionStore? store;
  final AccountController? account;

  @override
  State<MySubmissionsScreen> createState() => _MySubmissionsScreenState();
}

class _MySubmissionsScreenState extends State<MySubmissionsScreen> {
  late final SubmissionStore _store = widget.store ?? SubmissionStore.instance;
  late final AccountController _account =
      widget.account ?? AccountController.instance;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    _account.addListener(_changed);
    unawaited(() async {
      await _store.ensureLoaded();
      await _account.ensureLoaded();
      await _store.sendQueued();
      await _store.refreshStatuses();
    }());
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    _account.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  LatLng get _startPosition {
    final current =
        widget.controller.currentPoint ?? widget.controller.points.firstOrNull;
    return current?.position ?? const LatLng(35.0116, 135.7681);
  }

  void _openForm() {
    Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => SubmitSpotScreen(
          settings: widget.settings,
          works: widget.controller.plan.works,
          initialPosition: _startPosition,
          store: _store,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final items = _store.items;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(l10n.submissionsTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('submissions-new'),
        onPressed: _openForm,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: Text(l10n.submitTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          if (_store.pending > 0 && !_account.isSignedIn)
            _Banner(text: l10n.submissionsNeedSignIn(_store.pending)),
          if (_store.pending > 0 && !_account.isConfigured)
            _Banner(text: l10n.accountNotConfigured),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Text(
                l10n.submissionsEmpty,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final item in items)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                key: ValueKey('submission-${item.id}'),
                title: Text(item.name),
                subtitle: Text(
                  [
                    item.workTitle,
                    if (item.error != null &&
                        item.status == SubmissionStatus.queued)
                      item.error!,
                  ].join('\n'),
                ),
                isThreeLine: item.error != null,
                trailing: _StatusChip(status: item.status),
                onLongPress: item.status == SubmissionStatus.queued
                    ? () => _store.remove(item.id)
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final SubmissionStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final (label, color) = switch (status) {
      SubmissionStatus.queued => (
        l10n.submissionQueued,
        AppColors.textSecondary,
      ),
      SubmissionStatus.sent => (l10n.submissionSent, Colors.blue),
      SubmissionStatus.approved => (l10n.submissionApproved, Colors.green),
      SubmissionStatus.rejected => (l10n.submissionRejected, Colors.redAccent),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text),
    );
  }
}
