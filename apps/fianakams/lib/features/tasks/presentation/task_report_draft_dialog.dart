import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/domain/local_time.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/status_badge.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/task_item.dart';
import '../domain/task_report_draft.dart';
import '../domain/task_report_review.dart';
import 'task_report_drafts_providers.dart';
import 'task_report_review_providers.dart';

/// Ouvre la saisie locale d'un brouillon de compte rendu et de ses photos fictives
/// pour la personne effectivement assignée à la tâche. Aucun appel réseau n'est effectué.
///
/// Un [initialDraft] appartenant à un autre compte, une autre entreprise, une autre ferme
/// ou une autre tâche est ignoré afin de ne jamais importer des données hors périmètre.
Future<void> showTaskReportDraftDialog(
  BuildContext context, {
  required TaskItem task,
  required String userId,
  TaskReportDraft? initialDraft,
}) {
  if (!canEditTaskReportDraft(task: task, currentUserId: userId)) return Future.value();
  final scopedDraft = initialDraft != null && initialDraft.matchesScope(task: task, userId: userId)
      ? initialDraft
      : null;
  return showDialog<void>(
    context: context,
    builder: (context) => _TaskReportDraftDialog(task: task, userId: userId, initialDraft: scopedDraft),
  );
}

class _TaskReportDraftDialog extends ConsumerStatefulWidget {
  const _TaskReportDraftDialog({required this.task, required this.userId, this.initialDraft});

  final TaskItem task;
  final String userId;
  final TaskReportDraft? initialDraft;

  @override
  ConsumerState<_TaskReportDraftDialog> createState() => _TaskReportDraftDialogState();
}

class _TaskReportDraftDialogState extends ConsumerState<_TaskReportDraftDialog> {
  late final TextEditingController _comment;
  late final TextEditingController _quantity;
  late List<PendingTaskPhoto> _photos;
  String? _error;
  bool _saving = false;
  bool _closingForScopeChange = false;
  int? _prefilledRejectedRevision;

  @override
  void initState() {
    super.initState();
    final draft = widget.initialDraft;
    final validDraft = draft != null && draft.matchesScope(task: widget.task, userId: widget.userId) ? draft : null;
    _comment = TextEditingController(text: validDraft?.comment ?? '');
    _quantity = TextEditingController(text: validDraft?.quantityNote ?? '');
    _photos = List<PendingTaskPhoto>.of(validDraft?.photos ?? const []);
  }

  @override
  void dispose() {
    _comment.dispose();
    _quantity.dispose();
    super.dispose();
  }

  /// Vérifie que le compte, l'entreprise et la ferme de la tâche sont toujours le périmètre actif.
  bool _isScopeStillActive() {
    final activeUserId = ref.read(taskCurrentUserIdProvider);
    if (activeUserId != widget.userId) return false;
    final orgAsync = ref.read(currentOrganizationProvider);
    if (orgAsync.isLoading || orgAsync.hasError || orgAsync.value?.organization.id != widget.task.organizationId) {
      return false;
    }
    final scopeAsync = ref.read(farmScopeProvider);
    final farms = scopeAsync.value?.farms;
    if (scopeAsync.isLoading || scopeAsync.hasError || farms == null) return false;
    return farms.any((f) => f.farm.id == widget.task.farmId);
  }

  void _closeIfScopeChanged() {
    if (_closingForScopeChange || !mounted || _isScopeStillActive()) return;
    _closingForScopeChange = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _addPhoto() async {
    if (_saving || _photos.length >= taskReportMaxPhotosPerDraft) return;
    if (!_isScopeStillActive()) {
      _closeIfScopeChanged();
      return;
    }
    setState(() => _error = null);
    final picker = ref.read(taskPhotoPickerProvider);
    final picked = await picker.pickPhoto(task: widget.task, nextIndex: _photos.length + 1);
    if (!mounted || picked == null) return;
    if (!_isScopeStillActive()) {
      _closeIfScopeChanged();
      return;
    }
    final validationError = validatePendingPhoto(
      fileName: picked.fileName,
      mimeType: picked.mimeType,
      bytes: picked.bytes,
    );
    if (validationError != null) {
      setState(() => _error = validationError);
      return;
    }
    final photo = ref
        .read(taskReportDraftsRepositoryProvider)
        .createPendingPhoto(
          fileName: picked.fileName,
          mimeType: picked.mimeType,
          bytes: picked.bytes,
          now: ref.read(clockProvider)(),
        );
    setState(() => _photos = [..._photos, photo]);
  }

  void _removePhoto(String photoId) {
    if (_saving) return;
    if (!_isScopeStillActive()) {
      _closeIfScopeChanged();
      return;
    }
    setState(() {
      _photos = _photos.where((p) => p.id != photoId).toList();
      _error = null;
    });
  }

  Future<void> _save({bool queueForSync = false, int? correctionPreviousRevision}) async {
    if (_saving) return;
    if (!_isScopeStillActive()) {
      _closeIfScopeChanged();
      return;
    }
    final fieldErrors = validateTaskReportDraftInput(
      comment: _comment.text,
      quantityNote: _quantity.text,
      photos: _photos,
    );
    if (fieldErrors.isNotEmpty) {
      setState(() => _error = fieldErrors.values.first.first);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (!_isScopeStillActive()) {
        _closeIfScopeChanged();
        return;
      }
      final draftsRepo = ref.read(taskReportDraftsRepositoryProvider);
      final now = ref.read(clockProvider)();
      final existing = widget.initialDraft;
      final isStartingNewCorrection =
          correctionPreviousRevision != null &&
          (existing == null ||
              existing.previousRevision == null ||
              existing.previousRevision! < correctionPreviousRevision);
      if (existing == null || existing.isEditable || isStartingNewCorrection) {
        await draftsRepo.saveDraft(
          task: widget.task,
          userId: widget.userId,
          comment: _comment.text,
          quantityNote: _quantity.text,
          photos: _photos,
          now: now,
          previousRevision: correctionPreviousRevision ?? existing?.previousRevision,
        );
      }
      if (queueForSync && ref.read(canSyncTaskReportsProvider)) {
        await draftsRepo.queueDraftForSync(task: widget.task, userId: widget.userId, now: now);
        ref.invalidate(taskReportDraftsProvider);
        if (_isScopeStillActive()) {
          await ref.read(taskReportSyncControllerProvider.notifier).syncPendingNow();
          ref.invalidate(
            taskAssigneeServerReportProvider((
              organizationId: widget.task.organizationId,
              farmId: widget.task.farmId,
              taskId: widget.task.id,
              assigneeUserId: widget.userId,
            )),
          );
          ref.invalidate(
            taskServerReportProvider((
              organizationId: widget.task.organizationId,
              farmId: widget.task.farmId,
              taskId: widget.task.id,
            )),
          );
        }
      } else {
        ref.invalidate(taskReportDraftsProvider);
      }
      if (mounted) Navigator.of(context).pop();
    } on ValidationFailure catch (error) {
      if (!mounted) return;
      final firstMessage = error.fieldErrors.values.expand((v) => v).firstOrNull;
      setState(() {
        _saving = false;
        _error = firstMessage ?? error.message;
      });
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
    }
  }

  Future<void> _delete() async {
    if (_saving) return;
    if (!_isScopeStillActive()) {
      _closeIfScopeChanged();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(taskReportDraftsRepositoryProvider).deleteDraft(task: widget.task, userId: widget.userId);
      ref.invalidate(taskReportDraftsProvider);
      if (mounted) Navigator.of(context).pop();
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(taskCurrentUserIdProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(currentOrganizationProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(farmScopeProvider, (_, _) => _closeIfScopeChanged());

    final theme = Theme.of(context);
    final canSync = ref.watch(canSyncTaskReportsProvider);
    final syncUiState = ref.watch(taskReportSyncControllerProvider);
    final serverReportAsync = canSync
        ? ref.watch(
            taskAssigneeServerReportProvider((
              organizationId: widget.task.organizationId,
              farmId: widget.task.farmId,
              taskId: widget.task.id,
              assigneeUserId: widget.userId,
            )),
          )
        : const AsyncValue<ServerTaskReport?>.data(null);
    // Ne jamais réutiliser une ancienne valeur lors d'un rechargement ou changement de périmètre.
    final serverReport = !serverReportAsync.isLoading && !serverReportAsync.hasError && _isScopeStillActive()
        ? serverReportAsync.value
        : null;
    final isRejectedCorrection =
        serverReport != null && serverReport.validationStatus == TaskReportValidationStatus.rejected;
    final correctionPreviousRevision = isRejectedCorrection ? serverReport.revision : null;
    final hasLockedServerReport = serverReport != null && !isRejectedCorrection;
    final existingDraft = widget.initialDraft;
    final hasLocalDraftForCurrentCorrection =
        isRejectedCorrection && existingDraft != null && existingDraft.previousRevision == serverReport.revision;

    // Pré-remplir une seule fois les champs à partir de la révision rejetée si aucun
    // brouillon de correction local n'a encore été enregistré pour cette révision.
    if (isRejectedCorrection &&
        !hasLocalDraftForCurrentCorrection &&
        _prefilledRejectedRevision != serverReport.revision) {
      _prefilledRejectedRevision = serverReport.revision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_isScopeStillActive()) return;
        setState(() {
          _comment.text = serverReport.comment;
          _quantity.text = serverReport.quantityNote ?? '';
          _photos = <PendingTaskPhoto>[];
        });
      });
    }

    final currentStatus = hasLocalDraftForCurrentCorrection
        ? existingDraft.status
        : (isRejectedCorrection
              ? TaskReportLocalStatus.localDraft
              : (existingDraft?.status ?? TaskReportLocalStatus.localDraft));
    final canEditFields =
        !_saving &&
        !hasLockedServerReport &&
        (isRejectedCorrection
            ? (!hasLocalDraftForCurrentCorrection || existingDraft.isEditable)
            : (existingDraft?.isEditable ?? true));
    final canAddMore = canEditFields && _photos.length < taskReportMaxPhotosPerDraft;
    return AlertDialog(
      key: const Key('task-report-draft-dialog'),
      title: Text(widget.task.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FkStatusBadge(
                key: const Key('task-report-local-status'),
                label: currentStatus.detailLabel,
                tone: switch (currentStatus) {
                  TaskReportLocalStatus.synced => FkTone.success,
                  TaskReportLocalStatus.syncing => FkTone.info,
                  TaskReportLocalStatus.syncFailed => FkTone.danger,
                  TaskReportLocalStatus.localDraft || TaskReportLocalStatus.queued => FkTone.warning,
                },
                icon: switch (currentStatus) {
                  TaskReportLocalStatus.synced => Icons.cloud_done_outlined,
                  TaskReportLocalStatus.syncing => Icons.sync,
                  TaskReportLocalStatus.syncFailed => Icons.error_outline,
                  TaskReportLocalStatus.queued => Icons.schedule_send_outlined,
                  TaskReportLocalStatus.localDraft => Icons.cloud_off_outlined,
                },
              ),
              const SizedBox(height: FkSpacing.sm),
              Text(
                canSync
                    ? 'Brouillon conservé sur cet appareil pour votre compte. '
                          'Vous pouvez le mettre en attente hors connexion : il sera envoyé à l’API locale '
                          'et confirmé dès le retour de la connexion.'
                    : 'Brouillon enregistré uniquement sur cet appareil pour votre compte. '
                          'Les photos jointes ici sont fictives, enregistrées sur l’appareil et non envoyées.',
                style: theme.textTheme.bodySmall,
              ),
              if ((!isRejectedCorrection || hasLocalDraftForCurrentCorrection) &&
                  widget.initialDraft?.lastSyncError != null) ...[
                const SizedBox(height: FkSpacing.xs),
                Text(
                  widget.initialDraft!.lastSyncError!,
                  key: const Key('task-report-sync-error'),
                  style: theme.textTheme.bodySmall?.copyWith(color: FkColors.danger),
                ),
              ],
              if (serverReport != null && serverReport.validationStatus == TaskReportValidationStatus.rejected) ...[
                const SizedBox(height: FkSpacing.md),
                Container(
                  key: const Key('task-report-assignee-correction-notice'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(FkSpacing.sm),
                  decoration: BoxDecoration(
                    color: FkColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: FkColors.danger),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FkStatusBadge(
                        label: 'Correction demandée par le responsable (révision ${serverReport.revision})',
                        tone: FkTone.danger,
                        icon: Icons.edit_note_outlined,
                      ),
                      if (serverReport.reviewedAt case final decidedAt?) ...[
                        const SizedBox(height: FkSpacing.xs),
                        Text('Décision du ${formatTimestampUtc(decidedAt)}', style: theme.textTheme.bodySmall),
                      ],
                      if (serverReport.reviewNote case final note?) ...[
                        const SizedBox(height: FkSpacing.xs),
                        Text('Motif : $note', style: theme.textTheme.bodyMedium),
                      ],
                      const SizedBox(height: FkSpacing.xs),
                      Text(
                        'Corrigez votre compte rendu ci-dessous puis renvoyez la révision ${serverReport.revision + 1}. '
                        'La révision ${serverReport.revision} (décision, motif et pièces) est conservée dans l’historique immuable.',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (serverReport.photos.isNotEmpty) ...[
                        const SizedBox(height: FkSpacing.xs),
                        Text(
                          'Pièces archivées de la révision ${serverReport.revision} (${serverReport.photos.length}, métadonnées uniquement — images non consultables ici) : '
                          '${serverReport.photos.map((p) => p.fileName).join(', ')}',
                          key: const Key('task-report-assignee-archived-photos'),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ] else if (serverReport != null &&
                  serverReport.validationStatus == TaskReportValidationStatus.validated) ...[
                const SizedBox(height: FkSpacing.md),
                Container(
                  key: const Key('task-report-assignee-validated-notice'),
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
                      const FkStatusBadge(
                        label: 'Validé par le responsable',
                        tone: FkTone.success,
                        icon: Icons.verified_outlined,
                      ),
                      if (serverReport.reviewedAt case final decidedAt?) ...[
                        const SizedBox(height: FkSpacing.xs),
                        Text('Validé le ${formatTimestampUtc(decidedAt)}', style: theme.textTheme.bodySmall),
                      ],
                      if (serverReport.reviewNote case final note?) ...[
                        const SizedBox(height: FkSpacing.xs),
                        Text('Remarque : $note', style: theme.textTheme.bodyMedium),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: FkSpacing.md),
              TextField(
                key: const Key('task-report-comment-field'),
                controller: _comment,
                enabled: canEditFields,
                minLines: 3,
                maxLines: 5,
                maxLength: taskReportCommentMaxLength,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: const InputDecoration(
                  labelText: 'Compte rendu',
                  hintText: 'Décrire le travail réalisé ou les observations de terrain',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: FkSpacing.sm),
              TextField(
                key: const Key('task-report-quantity-field'),
                controller: _quantity,
                enabled: canEditFields,
                maxLength: taskReportQuantityMaxLength,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: const InputDecoration(
                  labelText: 'Quantité observée (facultatif)',
                  hintText: 'Ex. 42 œufs, 2 sacs',
                ),
              ),
              const SizedBox(height: FkSpacing.md),
              Wrap(
                spacing: FkSpacing.sm,
                runSpacing: FkSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    'Photos fictives sur appareil (${_photos.length}/$taskReportMaxPhotosPerDraft)',
                    style: theme.textTheme.titleSmall,
                  ),
                  OutlinedButton.icon(
                    key: const Key('task-report-add-photo'),
                    onPressed: canAddMore ? _addPhoto : null,
                    icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                    label: const Text('Joindre une photo fictive'),
                  ),
                ],
              ),
              const SizedBox(height: FkSpacing.sm),
              if (_photos.isEmpty)
                Text('Aucune photo fictive enregistrée.', style: theme.textTheme.bodySmall)
              else
                Column(
                  children: [
                    for (final photo in _photos)
                      Padding(
                        padding: const EdgeInsets.only(bottom: FkSpacing.xs),
                        child: Container(
                          key: Key('task-report-photo-${photo.id}'),
                          padding: const EdgeInsets.all(FkSpacing.sm),
                          decoration: BoxDecoration(
                            color: FkColors.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: FkColors.border),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.memory(
                                  photo.bytes,
                                  width: 36,
                                  height: 36,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      const Icon(Icons.photo_outlined, size: 28, color: FkColors.textMuted),
                                ),
                              ),
                              const SizedBox(width: FkSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      photo.fileName,
                                      style: theme.textTheme.bodyMedium,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Wrap(
                                      spacing: FkSpacing.xs,
                                      runSpacing: FkSpacing.xs,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          '${formatAttachmentSize(photo.sizeBytes)} · ${photo.mimeType}',
                                          style: theme.textTheme.bodySmall,
                                        ),
                                        FkStatusBadge(
                                          label: photo.status.label,
                                          tone: switch (photo.status) {
                                            PendingPhotoStatus.confirmed => FkTone.success,
                                            PendingPhotoStatus.uploaded => FkTone.info,
                                            PendingPhotoStatus.pendingUpload => FkTone.warning,
                                          },
                                          icon: switch (photo.status) {
                                            PendingPhotoStatus.confirmed => Icons.check_circle_outline,
                                            PendingPhotoStatus.uploaded => Icons.cloud_upload_outlined,
                                            PendingPhotoStatus.pendingUpload => Icons.phone_android_outlined,
                                          },
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                key: Key('task-report-remove-photo-${photo.id}'),
                                tooltip: 'Retirer cette photo fictive',
                                onPressed: canEditFields ? () => _removePhoto(photo.id) : null,
                                icon: const Icon(Icons.delete_outline, size: 20),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              if (_error != null) ...[
                const SizedBox(height: FkSpacing.sm),
                Text(
                  _error!,
                  key: const Key('task-report-error'),
                  style: theme.textTheme.bodySmall?.copyWith(color: FkColors.danger),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (existingDraft != null &&
            !hasLockedServerReport &&
            (!isRejectedCorrection || hasLocalDraftForCurrentCorrection) &&
            existingDraft.isEditable)
          TextButton(
            key: const Key('task-report-delete'),
            onPressed: _saving ? null : _delete,
            style: TextButton.styleFrom(foregroundColor: FkColors.danger),
            child: const Text('Supprimer le brouillon'),
          ),
        TextButton(
          key: const Key('task-report-cancel'),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
        if (canEditFields)
          OutlinedButton(
            key: const Key('task-report-save'),
            onPressed: _saving ? null : () => _save(correctionPreviousRevision: correctionPreviousRevision),
            child: const Text('Enregistrer le brouillon local'),
          ),
        if (canSync && !hasLockedServerReport && currentStatus != TaskReportLocalStatus.synced)
          FilledButton.icon(
            key: const Key('task-report-queue-sync'),
            onPressed: _saving
                ? null
                : () => _save(queueForSync: true, correctionPreviousRevision: correctionPreviousRevision),
            icon: Icon(
              syncUiState.backendReachable ? Icons.cloud_upload_outlined : Icons.schedule_send_outlined,
              size: 18,
            ),
            label: Text(
              isRejectedCorrection
                  ? (syncUiState.backendReachable
                        ? 'Renvoyer la révision ${serverReport.revision + 1}'
                        : 'Mettre la révision ${serverReport.revision + 1} en attente')
                  : (syncUiState.backendReachable ? 'Envoyer vers l’API locale' : 'Mettre en attente d’envoi'),
            ),
          ),
      ],
    );
  }
}
