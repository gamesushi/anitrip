import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_theme.dart';
import '../data/pilgrimage_repository.dart';
import '../l10n/app_localizations.dart';
import 'plan_import_package.dart';
import 'plan_import_preview_screen.dart';
import 'plan_link.dart';
import 'plan_transfer_background.dart';

/// Import a plan from a link: a `.sjhplan` file anywhere on the public web,
/// or a GitHub repository or release that has one attached.
class PlanLinkImportScreen extends StatefulWidget {
  const PlanLinkImportScreen({
    required this.repository,
    this.service,
    this.initialLink,
    super.key,
  });

  final PilgrimageRepository repository;
  final PlanLinkService? service;
  final String? initialLink;

  @override
  State<PlanLinkImportScreen> createState() => _PlanLinkImportScreenState();
}

enum _Stage { idle, checking, choosing, downloading, reading }

class _PlanLinkImportScreenState extends State<PlanLinkImportScreen> {
  late final PlanLinkService _service = widget.service ?? PlanLinkService();
  late final _input = TextEditingController(text: widget.initialLink ?? '');
  _Stage _stage = _Stage.idle;
  String? _error;
  String _releaseName = '';
  List<GitHubReleaseAsset> _assets = const [];
  List<DownloadedPlan> _innerPlans = const [];
  int _received = 0;
  int? _total;
  Completer<void>? _cancel;
  PlanTransferCancellation? _reading;

  bool get _busy =>
      _stage == _Stage.checking ||
      _stage == _Stage.downloading ||
      _stage == _Stage.reading;

  @override
  void initState() {
    super.initState();
    if (widget.initialLink?.trim().isNotEmpty == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    }
  }

  @override
  void dispose() {
    _cancelRun();
    _input.dispose();
    super.dispose();
  }

  void _cancelRun() {
    final cancel = _cancel;
    _cancel = null;
    if (cancel != null && !cancel.isCompleted) cancel.complete();
    _reading?.cancel();
    _reading = null;
  }

  String _message(AppLocalizations l10n, PlanLinkException e) =>
      switch (e.error) {
        PlanLinkError.empty => l10n.planLinkErrEmpty,
        PlanLinkError.invalid => l10n.planLinkErrInvalid,
        PlanLinkError.notHttps => l10n.planLinkErrNotHttps,
        PlanLinkError.notPublic => l10n.planLinkErrNotPublic,
        PlanLinkError.notFound => l10n.planLinkErrNotFound,
        PlanLinkError.refused => l10n.planLinkErrRefused('${e.statusCode}'),
        PlanLinkError.httpError => l10n.planLinkErrHttp('${e.statusCode}'),
        PlanLinkError.releaseNotFound => l10n.planLinkErrReleaseNotFound,
        PlanLinkError.rateLimited => l10n.planLinkErrRateLimited,
        PlanLinkError.releaseUnreadable => l10n.planLinkErrReleaseUnreadable,
        PlanLinkError.noPlanFiles => l10n.planLinkErrNoPlanFiles,
        PlanLinkError.tooLarge => l10n.planLinkErrTooLarge(
          formatPlanLinkBytes(planLinkMaxBytes),
        ),
        PlanLinkError.network => l10n.planLinkErrNetwork,
        PlanLinkError.notAPlan => l10n.planLinkErrNotAPlan,
        PlanLinkError.unavailable => l10n.planLinkErrUnavailable,
      };

  void _fail(PlanLinkException e) {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.idle;
      _error = _message(AppLocalizations.of(context)!, e);
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty || !mounted) return;
    setState(() => _input.text = text);
  }

  Future<void> _start() async {
    FocusScope.of(context).unfocus();
    if (!_service.available) {
      _fail(const PlanLinkException(PlanLinkError.unavailable));
      return;
    }
    setState(() {
      _error = null;
      _assets = const [];
      _innerPlans = const [];
      _stage = _Stage.checking;
    });
    try {
      final link = PlanLink.parse(_input.text);
      switch (link) {
        case PlanFileLink():
          await _download(link.uri, link.fileName);
        case GitHubReleaseLink():
          final release = parseGitHubRelease(await _service.fetchRelease(link));
          if (!mounted) return;
          if (release.assets.isEmpty) {
            throw const PlanLinkException(PlanLinkError.noPlanFiles);
          }
          if (release.assets.length == 1) {
            final only = release.assets.single;
            await _download(only.downloadUri, only.name);
            return;
          }
          setState(() {
            _releaseName = release.releaseName.isEmpty
                ? link.label
                : release.releaseName;
            _assets = release.assets;
            _stage = _Stage.choosing;
          });
      }
    } on PlanLinkException catch (e) {
      _fail(e);
    }
  }

  Future<void> _download(Uri uri, String fileName) async {
    final cancel = _cancel = Completer<void>();
    setState(() {
      _stage = _Stage.downloading;
      _received = 0;
      _total = null;
    });
    try {
      final bytes = await _service.download(
        uri,
        cancel: cancel.future,
        onProgress: (received, total) {
          if (mounted && !cancel.isCompleted) {
            setState(() {
              _received = received;
              _total = total;
            });
          }
        },
      );
      if (!mounted || cancel.isCompleted) return;
      final plans = plansInDownload(fileName, bytes);
      if (plans.length == 1) {
        await _open(plans.single);
      } else {
        setState(() {
          _innerPlans = plans;
          _stage = _Stage.choosing;
        });
      }
    } on PlanLinkException catch (e) {
      if (!cancel.isCompleted) _fail(e);
    } catch (_) {
      // Cancelled: the screen is already back to idle.
    } finally {
      if (identical(_cancel, cancel)) _cancel = null;
    }
  }

  Future<void> _open(DownloadedPlan plan) async {
    setState(() => _stage = _Stage.reading);
    final reading = _reading = PlanTransferCancellation();
    final PlanImportPackage package;
    try {
      // Large packages are unzipped off the UI thread.
      package = await readPlanImportPackageInBackground(
        plan.bytes,
        sourceName: plan.fileName,
        cancellation: reading,
      );
    } on PlanTransferCancelledException {
      return;
    } catch (_) {
      if (mounted && !reading.isCancelled) {
        _fail(const PlanLinkException(PlanLinkError.notAPlan));
      }
      return;
    } finally {
      if (identical(_reading, reading)) _reading = null;
    }
    if (!mounted || reading.isCancelled) return;
    setState(() => _stage = _Stage.idle);
    final imported = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => PlanImportPreviewScreen(
          importPackage: package,
          repository: widget.repository,
        ),
      ),
    );
    if (imported == true && mounted) Navigator.of(context).pop(true);
  }

  void _stop() {
    _cancelRun();
    setState(() => _stage = _Stage.idle);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(l10n.planLinkTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            l10n.planLinkIntro,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('plan-link-input'),
            controller: _input,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(
              labelText: l10n.planLinkLabel,
              hintText: 'https://github.com/owner/repo/releases',
              errorText: _error,
              errorMaxLines: 4,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: l10n.planLinkPaste,
                icon: const Icon(Icons.content_paste),
                onPressed: _busy ? null : _paste,
              ),
            ),
            onSubmitted: (_) => _start(),
          ),
          const SizedBox(height: 12),
          if (_busy)
            _Progress(
              label: switch (_stage) {
                _Stage.checking => l10n.planLinkChecking,
                _Stage.reading => l10n.planLinkReading,
                _ =>
                  _total == null
                      ? l10n.planLinkDownloading(formatPlanLinkBytes(_received))
                      : l10n.planLinkDownloadingOf(
                          formatPlanLinkBytes(_received),
                          formatPlanLinkBytes(_total!),
                        ),
              },
              value:
                  _stage == _Stage.downloading && _total != null && _total! > 0
                  ? (_received / _total!).clamp(0.0, 1.0)
                  : null,
              onCancel: _stage == _Stage.downloading ? _stop : null,
              cancelLabel: l10n.cancel,
            )
          else
            FilledButton(
              key: const ValueKey('plan-link-go'),
              onPressed: _start,
              child: Text(l10n.planLinkGo),
            ),
          if (_stage == _Stage.choosing && _assets.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              l10n.planLinkChooseAsset(_releaseName),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            for (final asset in _assets)
              Card(
                child: ListTile(
                  key: ValueKey('plan-link-asset-${asset.name}'),
                  leading: Icon(
                    asset.isPlan ? Icons.map_outlined : Icons.folder_zip,
                  ),
                  title: Text(asset.name),
                  subtitle: asset.size > 0
                      ? Text(formatPlanLinkBytes(asset.size))
                      : null,
                  trailing: const Icon(Icons.download_outlined),
                  onTap: () => _download(asset.downloadUri, asset.name),
                ),
              ),
          ],
          if (_stage == _Stage.choosing && _innerPlans.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              l10n.planLinkChooseInner,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            for (final plan in _innerPlans)
              Card(
                child: ListTile(
                  key: ValueKey('plan-link-inner-${plan.fileName}'),
                  leading: const Icon(Icons.map_outlined),
                  title: Text(plan.fileName),
                  subtitle: Text(formatPlanLinkBytes(plan.bytes.length)),
                  onTap: () => _open(plan),
                ),
              ),
          ],
          const SizedBox(height: 20),
          Text(
            l10n.planLinkSupported,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({
    required this.label,
    required this.value,
    required this.onCancel,
    required this.cancelLabel,
  });

  final String label;
  final double? value;
  final VoidCallback? onCancel;
  final String cancelLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(
          key: const ValueKey('plan-link-progress'),
          value: value,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Text(label)),
            if (onCancel != null)
              TextButton(onPressed: onCancel, child: Text(cancelLabel)),
          ],
        ),
      ],
    );
  }
}
