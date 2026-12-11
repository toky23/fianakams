import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/binary_put_transport.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/local/demo_identity.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/status_badge.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/task_item.dart';
import '../domain/task_report_draft.dart';
import '../domain/task_report_review.dart';
import 'task_report_drafts_providers.dart';
import 'task_report_review_providers.dart';
import 'tasks_providers.dart';

/// Ouvre l'examen d'un compte rendu de tâche réservé au responsable autorisé de la ferme
/// (strictement en mode `localApi` loopback). N'expose jamais les URL ni les octets des photos.
Future<void> showTaskReportReviewDialog(
  BuildContext context, {
  required TaskItem task,
  required String reviewerUserId,
}) => showDialog<void>(
  context: context,
  builder: (context) => _TaskReportReviewDialog(task: task, reviewerUserId: reviewerUserId),
);

class _TaskReportReviewDialog extends ConsumerStatefulWidget {
  const _TaskReportReviewDialog({required this.task, required this.reviewerUserId});

  final TaskItem task;
  final String reviewerUserId;

  @override
  ConsumerState<_TaskReportReviewDialog> createState() => _TaskReportReviewDialogState();
}

class _TaskReportReviewDialogState extends ConsumerState<_TaskReportReviewDialog> {
  final _noteController = TextEditingController();
  final Map<String, MemoryImage> _loadedPhotos = {};
  final Map<String, BinaryRequestCancelToken> _inFlightCancellations = {};
  final Set<String> _loadingPhotoIds = {};
  final Map<String, String> _photoErrors = {};
  int? _activeRevision;
  int _contextEpoch = 0;
  String? _error;
  bool _submitting = false;
  bool _closingForScopeChange = false;

  TaskReportReviewKey get _key =>
      (organizationId: widget.task.organizationId, farmId: widget.task.farmId, taskId: widget.task.id);

  @override
  void dispose() {
    _clearTransientPhotos();
    _noteController.dispose();
    super.dispose();
  }

  /// Évince explicitement du cache global Flutter l'instance exacte de [MemoryImage] utilisée.
  void _evictProvider(MemoryImage provider) {
    PaintingBinding.instance.imageCache.evict(provider, includeLive: true);
  }

  /// Annule tout chargement en vol, évince chaque photo privée du cache Flutter et vide l'état mémoire.
  void _clearTransientPhotos() {
    _contextEpoch += 1;
    for (final token in _inFlightCancellations.values) {
      token.cancel();
    }
    _inFlightCancellations.clear();
    for (final provider in _loadedPhotos.values) {
      _evictProvider(provider);
    }
    _loadedPhotos.clear();
    _loadingPhotoIds.clear();
    _photoErrors.clear();
  }

  /// Revalide que le compte courant est toujours responsable autorisé de l'entreprise et de la ferme.
  bool _isReviewerScopeStillActive() {
    if (!ref.read(canReviewTaskReportsProvider)) return false;
    if (ref.read(taskCurrentUserIdProvider) != widget.reviewerUserId) return false;
    final orgAsync = ref.read(currentOrganizationProvider);
    if (orgAsync.isLoading || orgAsync.hasError || orgAsync.value?.organization.id != widget.task.organizationId) {
      return false;
    }
    final scopeAsync = ref.read(farmScopeProvider);
    final farms = scopeAsync.value?.farms;
    if (scopeAsync.isLoading || scopeAsync.hasError || farms == null) return false;
    final matchingFarm = farms.where((f) => f.farm.id == widget.task.farmId).firstOrNull;
    return matchingFarm != null && matchingFarm.isManager;
  }

  void _closeIfScopeChanged() {
    if (_closingForScopeChange || !mounted || _isReviewerScopeStillActive()) return;
    _closingForScopeChange = true;
    _clearTransientPhotos();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _loadPhoto(ServerTaskReport report, ServerTaskReportPhoto photo) async {
    if (photo.status != ServerTaskReportPhotoStatus.ready) return;
    if (_loadingPhotoIds.contains(photo.id)) return;
    if (!_isReviewerScopeStillActive()) {
      _closeIfScopeChanged();
      return;
    }
    final repo = ref.read(taskReportReviewRepositoryProvider);
    if (repo == null) return;

    final epoch = _contextEpoch;
    final expectedRevision = report.revision;
    final cancelToken = BinaryRequestCancelToken();
    _inFlightCancellations[photo.id]?.cancel();
    _inFlightCancellations[photo.id] = cancelToken;

    setState(() {
      _loadingPhotoIds.add(photo.id);
      _photoErrors.remove(photo.id);
    });

    try {
      final bytes = await repo.fetchPhotoBytes(
        organizationId: widget.task.organizationId,
        farmId: widget.task.farmId,
        taskId: widget.task.id,
        photoId: photo.id,
        expectedRevision: expectedRevision,
        cancelToken: cancelToken,
        isContextValid: () =>
            mounted &&
            _contextEpoch == epoch &&
            _activeRevision == expectedRevision &&
            _isReviewerScopeStillActive() &&
            ref.read(taskServerReportProvider(_key)).value?.revision == expectedRevision,
      );
      if (!mounted) return;
      if (!_isReviewerScopeStillActive()) {
        _closeIfScopeChanged();
        return;
      }
      final currentRevision = ref.read(taskServerReportProvider(_key)).value?.revision;
      if (_contextEpoch != epoch || currentRevision != expectedRevision || cancelToken.isCancelled) {
        return;
      }
      final previous = _loadedPhotos[photo.id];
      if (previous != null) _evictProvider(previous);
      setState(() {
        _loadingPhotoIds.remove(photo.id);
        _loadedPhotos[photo.id] = MemoryImage(bytes);
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      if (!_isReviewerScopeStillActive()) {
        _closeIfScopeChanged();
        return;
      }
      if (_contextEpoch != epoch || cancelToken.isCancelled) return;
      if (failure is ConflictFailure) {
        ref.invalidate(taskServerReportProvider(_key));
      }
      final previous = _loadedPhotos.remove(photo.id);
      if (previous != null) _evictProvider(previous);
      setState(() {
        _loadingPhotoIds.remove(photo.id);
        _photoErrors[photo.id] = failure.message;
      });
    } finally {
      if (identical(_inFlightCancellations[photo.id], cancelToken)) {
        _inFlightCancellations.remove(photo.id);
      }
      if (mounted && _contextEpoch == epoch && _loadingPhotoIds.contains(photo.id)) {
        setState(() => _loadingPhotoIds.remove(photo.id));
      }
    }
  }

  void _hidePhoto(String photoId) {
    _inFlightCancellations.remove(photoId)?.cancel();
    final removed = _loadedPhotos.remove(photoId);
    if (removed != null) _evictProvider(removed);
    setState(() {
      _loadingPhotoIds.remove(photoId);
      _photoErrors.remove(photoId);
    });
  }

  String _userDisplayName(String userId) {
    final profile = demoIdentities.where((p) => p.userId == userId).firstOrNull;
    return profile == null ? userId : profile.label;
  }

  Future<void> _submitDecision(TaskReportValidationStatus decision, {required int expectedRevision}) async {
    if (_submitting) return;
    if (!_isReviewerScopeStillActive()) {
      _closeIfScopeChanged();
      return;
    }

    final validationError = validateTaskReportReviewNote(decision: decision, rawNote: _noteController.text);
    if (validationError != null) {
      setState(() => _error = validationError);
      return;
    }

    final repo = ref.read(taskReportReviewRepositoryProvider);
    if (repo == null) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await repo.reviewReport(
        organizationId: widget.task.organizationId,
        farmId: widget.task.farmId,
        taskId: widget.task.id,
        decision: decision,
        reviewNote: _noteController.text,
        expectedRevision: expectedRevision,
      );
      if (!mounted) return;
      if (!_isReviewerScopeStillActive()) {
        _closeIfScopeChanged();
        return;
      }
      ref.invalidate(taskServerReportProvider(_key));
      ref.invalidate(tasksProvider);
      setState(() => _submitting = false);
    } on AppFailure catch (failure) {
      if (!mounted) return;
      if (!_isReviewerScopeStillActive()) {
        _closeIfScopeChanged();
        return;
      }
      // En cas de décision concurrente (409) ou de règle métier (422), rafraîchir l'état réel.
      ref.invalidate(taskServerReportProvider(_key));
      ref.invalidate(tasksProvider);
      setState(() {
        _submitting = false;
        _error = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(canReviewTaskReportsProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(taskCurrentUserIdProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(currentOrganizationProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(farmScopeProvider, (_, _) => _closeIfScopeChanged());

    final theme = Theme.of(context);
    final reportAsync = ref.watch(taskServerReportProvider(_key));
    final report = reportAsync.value;
    if (report != null && _activeRevision != report.revision) {
      if (_activeRevision != null) {
        _clearTransientPhotos();
      }
      _activeRevision = report.revision;
    }

    return AlertDialog(
      key: const Key('task-report-review-dialog'),
      title: Text('Examen — ${widget.task.title}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: SingleChildScrollView(
          child: reportAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: FkSpacing.lg),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (error, _) => Text(
              error is AppFailure ? error.message : 'Impossible de charger le compte rendu.',
              key: const Key('task-report-review-load-error'),
              style: theme.textTheme.bodyMedium?.copyWith(color: FkColors.danger),
            ),
            data: (data) {
              if (data == null) {
                return const Text(
                  'Aucun compte rendu n’a encore été soumis pour cette tâche.',
                  key: Key('task-report-review-empty'),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: FkSpacing.xs,
                    runSpacing: FkSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FkStatusBadge(
                        key: const Key('task-report-review-status'),
                        label: data.validationStatus.label,
                        tone: switch (data.validationStatus) {
                          TaskReportValidationStatus.validated => FkTone.success,
                          TaskReportValidationStatus.rejected => FkTone.danger,
                          TaskReportValidationStatus.submitted => FkTone.warning,
                        },
                        icon: switch (data.validationStatus) {
                          TaskReportValidationStatus.validated => Icons.verified_outlined,
                          TaskReportValidationStatus.rejected => Icons.edit_note_outlined,
                          TaskReportValidationStatus.submitted => Icons.hourglass_top_outlined,
                        },
                      ),
                      FkStatusBadge(
                        key: const Key('task-report-review-revision'),
                        label: 'Révision ${data.revision}',
                        tone: FkTone.info,
                        icon: Icons.history_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: FkSpacing.sm),
                  Text(
                    'Soumis par ${_userDisplayName(data.authorUserId)} le ${formatTimestampUtc(data.submittedAt)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: FkSpacing.md),
                  Text('Compte rendu', style: theme.textTheme.titleSmall),
                  const SizedBox(height: FkSpacing.xs),
                  Text(data.comment.isEmpty ? '—' : data.comment, style: theme.textTheme.bodyMedium),
                  if (data.quantityNote case final qty?) ...[
                    const SizedBox(height: FkSpacing.sm),
                    Text('Quantité observée : $qty', style: theme.textTheme.bodyMedium),
                  ],
                  const SizedBox(height: FkSpacing.md),
                  Text('Photos déclarées (${data.photos.length})', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    'Consultation temporaire en mémoire réservée aux photos confirmées de la révision courante '
                    '(sans sauvegarde locale). Les photos en attente et les archives restent en métadonnées uniquement.',
                    key: const Key('task-report-review-photos-metadata-only-note'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: FkSpacing.xs),
                  if (data.photos.isEmpty)
                    Text('Aucune photo jointe.', style: theme.textTheme.bodySmall)
                  else
                    Column(
                      children: [
                        for (final photo in data.photos)
                          Padding(
                            padding: const EdgeInsets.only(bottom: FkSpacing.xs),
                            child: Container(
                              key: Key('task-report-review-photo-${photo.id}'),
                              padding: const EdgeInsets.all(FkSpacing.sm),
                              decoration: BoxDecoration(
                                color: FkColors.background,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: FkColors.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        photo.status == ServerTaskReportPhotoStatus.ready
                                            ? Icons.image_outlined
                                            : Icons.description_outlined,
                                        size: 22,
                                        color: FkColors.textMuted,
                                      ),
                                      const SizedBox(width: FkSpacing.sm),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(photo.fileName, overflow: TextOverflow.ellipsis),
                                            Text(
                                              '${formatAttachmentSize(photo.sizeBytes)} · ${photo.mimeType}',
                                              style: theme.textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      FkStatusBadge(
                                        label: photo.status.label,
                                        tone: switch (photo.status) {
                                          ServerTaskReportPhotoStatus.ready => FkTone.success,
                                          ServerTaskReportPhotoStatus.pendingUpload => FkTone.warning,
                                          ServerTaskReportPhotoStatus.rejected => FkTone.danger,
                                        },
                                      ),
                                      if (photo.status == ServerTaskReportPhotoStatus.ready) ...[
                                        const SizedBox(width: FkSpacing.xs),
                                        if (_loadingPhotoIds.contains(photo.id))
                                          SizedBox(
                                            key: Key('task-report-review-photo-loading-${photo.id}'),
                                            width: 18,
                                            height: 18,
                                            child: const CircularProgressIndicator(strokeWidth: 2),
                                          )
                                        else if (_loadedPhotos.containsKey(photo.id))
                                          TextButton(
                                            key: Key('task-report-review-photo-hide-${photo.id}'),
                                            onPressed: () => _hidePhoto(photo.id),
                                            child: const Text('Masquer'),
                                          )
                                        else
                                          OutlinedButton.icon(
                                            key: Key('task-report-review-photo-view-${photo.id}'),
                                            onPressed: () => _loadPhoto(data, photo),
                                            icon: const Icon(Icons.visibility_outlined, size: 16),
                                            label: Text(
                                              _photoErrors.containsKey(photo.id) ? 'Réessayer' : 'Voir la photo',
                                            ),
                                          ),
                                      ],
                                    ],
                                  ),
                                  if (_loadedPhotos[photo.id] case final photoProvider?) ...[
                                    const SizedBox(height: FkSpacing.sm),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(maxHeight: 280),
                                        child: Image(
                                          image: photoProvider,
                                          key: Key('task-report-review-photo-image-${photo.id}'),
                                          fit: BoxFit.contain,
                                          gaplessPlayback: false,
                                          errorBuilder: (_, _, _) => Text(
                                            'Impossible d’afficher l’image décodée.',
                                            style: theme.textTheme.bodySmall?.copyWith(color: FkColors.danger),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (_photoErrors[photo.id] case final photoError?) ...[
                                    const SizedBox(height: FkSpacing.xs),
                                    Text(
                                      photoError,
                                      key: Key('task-report-review-photo-error-${photo.id}'),
                                      style: theme.textTheme.bodySmall?.copyWith(color: FkColors.danger),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  if (data.isAwaitingReview) ...[
                    if (data.hasPendingPhotos) ...[
                      const SizedBox(height: FkSpacing.sm),
                      Text(
                        'Validation bloquée tant que toutes les photos ne sont pas confirmées sur le serveur.',
                        key: const Key('task-report-review-pending-photos-warning'),
                        style: theme.textTheme.bodySmall?.copyWith(color: FkColors.warning),
                      ),
                    ],
                    const SizedBox(height: FkSpacing.md),
                    TextField(
                      key: const Key('task-report-review-note-field'),
                      controller: _noteController,
                      enabled: !_submitting,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: taskReportReviewNoteMaxLength,
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      decoration: const InputDecoration(
                        labelText: 'Motif / remarque de décision',
                        hintText: 'Obligatoire pour demander une correction, facultatif pour valider',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: FkSpacing.md),
                    Container(
                      key: const Key('task-report-review-decision-summary'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(FkSpacing.sm),
                      decoration: BoxDecoration(
                        color: FkColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: FkColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Décision enregistrée : ${data.validationStatus.label}',
                            style: theme.textTheme.titleSmall,
                          ),
                          if (data.reviewedByUserId case final reviewerId?) ...[
                            const SizedBox(height: 4),
                            Text('Par : ${_userDisplayName(reviewerId)}', style: theme.textTheme.bodySmall),
                          ],
                          if (data.reviewedAt case final decidedAt?) ...[
                            const SizedBox(height: 2),
                            Text('Le : ${formatTimestampUtc(decidedAt)}', style: theme.textTheme.bodySmall),
                          ],
                          if (data.reviewNote case final note?) ...[
                            const SizedBox(height: FkSpacing.xs),
                            Text('Motif : $note', style: theme.textTheme.bodyMedium),
                          ],
                          if (data.validationStatus == TaskReportValidationStatus.rejected) ...[
                            const SizedBox(height: FkSpacing.xs),
                            Text(
                              'La tâche est repassée « En cours » : l’employé assigné peut corriger et renvoyer une nouvelle révision.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (data.previousRevisions.isNotEmpty) ...[
                    const SizedBox(height: FkSpacing.md),
                    Container(
                      key: const Key('task-report-review-history'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(FkSpacing.sm),
                      decoration: BoxDecoration(
                        color: FkColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: FkColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Historique immuable des révisions précédentes (${data.previousRevisions.length})',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: FkSpacing.xs),
                          for (final prev in data.previousRevisions.reversed) ...[
                            Container(
                              key: Key('task-report-review-history-rev-${prev.revision}'),
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: FkSpacing.xs),
                              padding: const EdgeInsets.all(FkSpacing.xs),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: FkColors.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Révision ${prev.revision} · ${prev.validationStatus.label} le ${formatTimestampUtc(prev.reviewedAt)}',
                                    style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  Text(
                                    'Par : ${_userDisplayName(prev.reviewedByUserId)} · Soumis le ${formatTimestampUtc(prev.submittedAt)}',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text('Motif : ${prev.reviewNote}', style: theme.textTheme.bodySmall),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Compte rendu : ${prev.comment.isEmpty ? '—' : prev.comment}',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  if (prev.quantityNote case final prevQty?)
                                    Text('Quantité : $prevQty', style: theme.textTheme.bodySmall),
                                  if (prev.photos.isNotEmpty)
                                    Text(
                                      'Pièces (${prev.photos.length}, métadonnées uniquement — images non consultables) : '
                                      '${prev.photos.map((p) => '${p.fileName} (${p.status.label})').join(', ')}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: FkSpacing.sm),
                    Text(
                      _error!,
                      key: const Key('task-report-review-error'),
                      style: theme.textTheme.bodySmall?.copyWith(color: FkColors.danger),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('task-report-review-close'),
          onPressed: _submitting
              ? null
              : () {
                  _clearTransientPhotos();
                  Navigator.of(context).pop();
                },
          child: const Text('Fermer'),
        ),
        if (report != null && report.isAwaitingReview) ...[
          OutlinedButton.icon(
            key: const Key('task-report-review-reject'),
            onPressed: _submitting
                ? null
                : () => _submitDecision(TaskReportValidationStatus.rejected, expectedRevision: report.revision),
            icon: const Icon(Icons.edit_note_outlined, size: 18),
            label: const Text('Demander une correction'),
          ),
          FilledButton.icon(
            key: const Key('task-report-review-validate'),
            onPressed: _submitting || !report.canBeValidated
                ? null
                : () => _submitDecision(TaskReportValidationStatus.validated, expectedRevision: report.revision),
            icon: const Icon(Icons.check_circle_outline, size: 18),
            label: const Text('Valider le compte rendu'),
          ),
        ],
      ],
    );
  }
}
