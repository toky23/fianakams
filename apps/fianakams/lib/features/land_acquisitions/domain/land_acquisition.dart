import 'package:flutter/foundation.dart';

/// Suivi interne d'acquisition foncière. Les étapes reprennent le processus de la
/// famille : elles ne certifient ni une procédure légale ni la validité d'un titre.

enum AcquisitionStatus {
  prospection('Prospection'),
  study('Étude'),
  acquisition('Acquisition en cours'),
  procedures('Démarches administratives'),
  closed('Clôturé'),
  suspended('Suspendu'),
  abandoned('Abandonné');

  const AcquisitionStatus(this.label);
  final String label;

  String get wire => switch (this) {
    prospection => 'prospection',
    study => 'study',
    acquisition => 'acquisition',
    procedures => 'procedures',
    closed => 'closed',
    suspended => 'suspended',
    abandoned => 'abandoned',
  };

  static AcquisitionStatus fromJson(String value) => values.firstWhere(
    (s) => s.wire == value,
    orElse: () => throw FormatException('État de dossier inconnu : $value'),
  );
}

/// Disponibilité pour l'exploitation : déclarée, indépendante du paiement et du titre.
enum OperationalAvailability {
  notDeclared('Disponibilité non déclarée'),
  available('Disponible pour l’exploitation'),
  unavailable('Indisponible pour l’exploitation');

  const OperationalAvailability(this.label);
  final String label;

  static OperationalAvailability fromJson(String value) => switch (value) {
    'not_declared' => notDeclared,
    'available' => available,
    'unavailable' => unavailable,
    _ => throw FormatException('Disponibilité inconnue : $value'),
  };
}

enum SellerPaymentStatus {
  noAgreement('Sans prix convenu'),
  unpaid('Vendeur non payé'),
  partial('Vendeur partiellement payé'),
  paid('Vendeur intégralement payé'),
  overpaid('Trop-perçu à traiter');

  const SellerPaymentStatus(this.label);
  final String label;

  static SellerPaymentStatus fromJson(String value) => switch (value) {
    'no_agreement' => noAgreement,
    'unpaid' => unpaid,
    'partial' => partial,
    'paid' => paid,
    'overpaid' => overpaid,
    _ => throw FormatException('État de paiement inconnu : $value'),
  };
}

enum StepStatus {
  todo('À faire'),
  inProgress('En cours'),
  waitingThirdParty('En attente d’un tiers'),
  blocked('Bloquée'),
  done('Terminée'),
  notApplicable('Sans objet');

  const StepStatus(this.label);
  final String label;

  static StepStatus fromJson(String value) => switch (value) {
    'todo' => todo,
    'in_progress' => inProgress,
    'waiting_third_party' => waitingThirdParty,
    'blocked' => blocked,
    'done' => done,
    'not_applicable' => notApplicable,
    _ => throw FormatException('État d’étape inconnu : $value'),
  };
}

const partyRoleLabels = {'seller': 'Vendeur', 'notary': 'Notaire', 'surveyor': 'Géomètre', 'other': 'Autre'};

const documentRoleLabels = {
  'contract': 'Contrat',
  'receipt': 'Reçu',
  'plan': 'Plan',
  'identity': 'Pièce d’identité',
  'note': 'Note',
  'other': 'Autre pièce',
};

const feeCategoryLabels = {
  'seller_price': 'Prix vendeur',
  'notary': 'Notaire',
  'surveyor': 'Géomètre',
  'boundary': 'Bornage',
  'registration': 'Enregistrement',
  'title': 'Titre',
  'travel': 'Déplacements',
  'other': 'Autres frais',
};

@immutable
class AcquisitionProgress {
  const AcquisitionProgress({
    required this.applicableSteps,
    required this.doneSteps,
    required this.blockedSteps,
    required this.waitingSteps,
    required this.overdueSteps,
    required this.percentDone,
    required this.nextDueDate,
  });

  factory AcquisitionProgress.fromJson(Map<String, dynamic> json) => AcquisitionProgress(
    applicableSteps: json['applicableSteps'] as int,
    doneSteps: json['doneSteps'] as int,
    blockedSteps: json['blockedSteps'] as int,
    waitingSteps: json['waitingSteps'] as int,
    overdueSteps: json['overdueSteps'] as int,
    percentDone: json['percentDone'] as int,
    nextDueDate: json['nextDueDate'] as String?,
  );

  final int applicableSteps;
  final int doneSteps;
  final int blockedSteps;
  final int waitingSteps;
  final int overdueSteps;
  final int percentDone;
  final String? nextDueDate;
}

@immutable
class SellerPayment {
  const SellerPayment({
    required this.paidNetMinor,
    required this.remainingMinor,
    required this.overpaidMinor,
    required this.status,
  });

  factory SellerPayment.fromJson(Map<String, dynamic> json) => SellerPayment(
    paidNetMinor: json['paidNetMinor'] as int,
    remainingMinor: json['remainingMinor'] as int,
    overpaidMinor: json['overpaidMinor'] as int,
    status: SellerPaymentStatus.fromJson(json['status'] as String),
  );

  final int paidNetMinor;
  final int remainingMinor;
  final int overpaidMinor;
  final SellerPaymentStatus status;
}

@immutable
class LandAcquisitionSummary {
  const LandAcquisitionSummary({
    required this.id,
    required this.reference,
    required this.name,
    required this.region,
    required this.commune,
    required this.destinationFarmId,
    required this.destinationFarmName,
    required this.status,
    required this.responsibleUserId,
    required this.availability,
    required this.announcedSurfaceHa,
    required this.measuredSurfaceHa,
    required this.progress,
    required this.sellerPayment,
  });

  factory LandAcquisitionSummary.fromJson(Map<String, dynamic> json) {
    final destination = json['destinationFarm'] as Map<String, dynamic>?;
    return LandAcquisitionSummary(
      id: json['id'] as String,
      reference: json['reference'] as String,
      name: json['name'] as String,
      region: json['region'] as String,
      commune: json['commune'] as String,
      destinationFarmId: destination?['id'] as String?,
      destinationFarmName: destination?['name'] as String?,
      status: AcquisitionStatus.fromJson(json['status'] as String),
      responsibleUserId: json['responsibleUserId'] as String?,
      availability: OperationalAvailability.fromJson(json['operationalAvailability'] as String),
      announcedSurfaceHa: json['announcedSurfaceHa'] as String?,
      measuredSurfaceHa: json['measuredSurfaceHa'] as String?,
      progress: AcquisitionProgress.fromJson(json['progress'] as Map<String, dynamic>),
      sellerPayment: json['sellerPayment'] == null
          ? null
          : SellerPayment.fromJson(json['sellerPayment'] as Map<String, dynamic>),
    );
  }

  final String id;
  final String reference;
  final String name;
  final String region;
  final String commune;

  /// `null` : ferme de destination pas encore définie (dossier central).
  final String? destinationFarmId;
  final String? destinationFarmName;
  final AcquisitionStatus status;

  /// Sert uniquement au filtre : jamais affiché, le nom du responsable n'est pas dans la liste.
  final String? responsibleUserId;
  final OperationalAvailability availability;
  final String? announcedSurfaceHa;
  final String? measuredSurfaceHa;
  final AcquisitionProgress progress;

  /// `null` sans droit de lecture financière.
  final SellerPayment? sellerPayment;
}

/// Filtre d'échéance appliqué à la liste, à partir de l'avancement déjà fourni
/// (`overdueSteps`, `nextDueDate`) : aucune donnée supplémentaire n'est requise.
///
/// Les dates portent sur les étapes encore ouvertes ; « en retard » est donc un sous-ensemble
/// de « avec échéance ».
enum AcquisitionDueFilter {
  overdue('En retard'),
  withDueDate('Avec échéance'),
  withoutDueDate('Sans échéance');

  const AcquisitionDueFilter(this.label);
  final String label;

  bool matches(LandAcquisitionSummary item) => switch (this) {
    overdue => item.progress.overdueSteps > 0,
    withDueDate => item.progress.nextDueDate != null,
    withoutDueDate => item.progress.nextDueDate == null,
  };

  /// `null` : aucun filtre d'échéance.
  static List<LandAcquisitionSummary> apply(List<LandAcquisitionSummary> items, AcquisitionDueFilter? filter) =>
      filter == null ? items : items.where(filter.matches).toList();
}

@immutable
class AcquisitionStep {
  const AcquisitionStep({
    required this.id,
    required this.label,
    required this.order,
    required this.status,
    required this.dueDate,
    required this.actualDate,
    required this.blockedReason,
  });

  factory AcquisitionStep.fromJson(Map<String, dynamic> json) => AcquisitionStep(
    id: json['id'] as String,
    label: json['label'] as String,
    order: json['order'] as int,
    status: StepStatus.fromJson(json['status'] as String),
    dueDate: json['dueDate'] as String?,
    actualDate: json['actualDate'] as String?,
    blockedReason: json['blockedReason'] as String?,
  );

  final String id;
  final String label;
  final int order;
  final StepStatus status;
  final String? dueDate;
  final String? actualDate;
  final String? blockedReason;
}

@immutable
class AcquisitionFollowUp {
  const AcquisitionFollowUp({required this.stepId, required this.date, required this.action, this.nextFollowUpDate});

  factory AcquisitionFollowUp.fromJson(Map<String, dynamic> json) => AcquisitionFollowUp(
    stepId: json['stepId'] as String?,
    date: json['date'] as String,
    action: json['action'] as String,
    nextFollowUpDate: json['nextFollowUpDate'] as String?,
  );

  final String? stepId;
  final String date;
  final String action;
  final String? nextFollowUpDate;
}

@immutable
class AcquisitionParty {
  const AcquisitionParty({required this.role, required this.displayName, required this.contact});

  factory AcquisitionParty.fromJson(Map<String, dynamic> json) => AcquisitionParty(
    role: json['role'] as String,
    displayName: json['displayName'] as String,
    contact: json['contact'] as String?,
  );

  final String role;
  final String displayName;

  /// `null` quand l'accès aux coordonnées n'est pas accordé.
  final String? contact;
}

@immutable
class AcquisitionDocument {
  const AcquisitionDocument({required this.id, required this.stepId, required this.role, required this.title});

  factory AcquisitionDocument.fromJson(Map<String, dynamic> json) => AcquisitionDocument(
    id: json['id'] as String,
    stepId: json['stepId'] as String?,
    role: json['role'] as String,
    title: json['restricted'] == true ? null : json['title'] as String?,
  );

  final String id;
  final String? stepId;
  final String role;

  /// `null` pour une pièce sensible masquée.
  final String? title;

  bool get restricted => title == null;
}

@immutable
class LandAcquisitionDetail {
  const LandAcquisitionDetail({
    required this.summary,
    required this.announcedSurfaceSource,
    required this.measuredSurfaceSource,
    required this.availabilityDeclaredAt,
    required this.closureReason,
    required this.steps,
    required this.followUps,
    required this.parties,
    required this.documents,
    required this.financeRead,
    required this.documentsRead,
  });

  factory LandAcquisitionDetail.fromJson(Map<String, dynamic> json) {
    final access = json['access'] as Map<String, dynamic>;
    final declaration = json['availabilityDeclaration'] as Map<String, dynamic>;
    final closure = json['closure'] as Map<String, dynamic>?;
    List<Map<String, dynamic>> list(String key) => (json[key] as List).cast<Map<String, dynamic>>();
    return LandAcquisitionDetail(
      summary: LandAcquisitionSummary.fromJson({...json, 'sellerPayment': null}),
      announcedSurfaceSource: json['announcedSurfaceSource'] as String?,
      measuredSurfaceSource: json['measuredSurfaceSource'] as String?,
      availabilityDeclaredAt: declaration['declaredAt'] == null
          ? null
          : DateTime.parse(declaration['declaredAt'] as String),
      closureReason: closure?['reason'] as String?,
      steps: list('steps').map(AcquisitionStep.fromJson).toList(),
      followUps: list('followUps').map(AcquisitionFollowUp.fromJson).toList(),
      parties: list('parties').map(AcquisitionParty.fromJson).toList(),
      documents: list('documents').map(AcquisitionDocument.fromJson).toList(),
      financeRead: access['financeRead'] as bool,
      documentsRead: access['documentsRead'] as bool,
    );
  }

  final LandAcquisitionSummary summary;
  final String? announcedSurfaceSource;
  final String? measuredSurfaceSource;
  final DateTime? availabilityDeclaredAt;

  /// Clôture explicite avec motif ; jamais déduite du paiement intégral.
  final String? closureReason;
  final List<AcquisitionStep> steps;
  final List<AcquisitionFollowUp> followUps;
  final List<AcquisitionParty> parties;
  final List<AcquisitionDocument> documents;
  final bool financeRead;
  final bool documentsRead;
}

@immutable
class FeeCategoryLine {
  const FeeCategoryLine({
    required this.category,
    required this.budgetMinor,
    required this.validatedMinor,
    required this.paidMinor,
  });

  final String category;
  final int? budgetMinor;
  final int validatedMinor;
  final int paidMinor;
}

@immutable
class AcquisitionFinancialSummary {
  const AcquisitionFinancialSummary({
    required this.agreedPriceMinor,
    required this.agreementVersion,
    required this.seller,
    required this.feesValidatedMinor,
    required this.feesPaidMinor,
    required this.feesRemainingMinor,
    required this.feesDraftMinor,
    required this.byCategory,
    required this.budgetMinor,
    required this.totalCommittedMinor,
    required this.totalPaidNetMinor,
    required this.refundsReceivedMinor,
    required this.advancedMinor,
    required this.reimbursedMinor,
    required this.outstandingAdvanceMinor,
    required this.warnings,
  });

  factory AcquisitionFinancialSummary.fromJson(Map<String, dynamic> json) {
    final fees = json['fees'] as Map<String, dynamic>;
    final advances = json['memberAdvances'] as Map<String, dynamic>;
    return AcquisitionFinancialSummary(
      agreedPriceMinor: json['agreedPriceMinor'] as int?,
      agreementVersion: json['agreementVersion'] as int?,
      seller: SellerPayment.fromJson(json['seller'] as Map<String, dynamic>),
      feesValidatedMinor: fees['validatedMinor'] as int,
      feesPaidMinor: fees['paidNetMinor'] as int,
      feesRemainingMinor: fees['remainingMinor'] as int,
      feesDraftMinor: fees['draftMinor'] as int,
      byCategory: [
        for (final line in (fees['byCategory'] as List).cast<Map<String, dynamic>>())
          FeeCategoryLine(
            category: line['category'] as String,
            budgetMinor: line['budgetMinor'] as int?,
            validatedMinor: line['validatedMinor'] as int,
            paidMinor: line['paidMinor'] as int,
          ),
      ],
      budgetMinor: json['budgetMinor'] as int,
      totalCommittedMinor: json['totalCommittedMinor'] as int,
      totalPaidNetMinor: json['totalPaidNetMinor'] as int,
      refundsReceivedMinor: json['refundsReceivedMinor'] as int,
      advancedMinor: advances['advancedMinor'] as int,
      reimbursedMinor: advances['reimbursedMinor'] as int,
      outstandingAdvanceMinor: advances['outstandingMinor'] as int,
      warnings: (json['warnings'] as List).cast<String>(),
    );
  }

  final int? agreedPriceMinor;
  final int? agreementVersion;
  final SellerPayment seller;
  final int feesValidatedMinor;
  final int feesPaidMinor;
  final int feesRemainingMinor;

  /// Estimations non validées : ni engagement ni coût.
  final int feesDraftMinor;
  final List<FeeCategoryLine> byCategory;
  final int budgetMinor;
  final int totalCommittedMinor;
  final int totalPaidNetMinor;
  final int refundsReceivedMinor;
  final int advancedMinor;
  final int reimbursedMinor;
  final int outstandingAdvanceMinor;
  final List<String> warnings;
}
