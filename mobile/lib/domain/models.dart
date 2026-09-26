import 'dart:convert';

/// Server javoblarining mobil ko'rinishi. Maydon nomlari server bilan bir xil.
class ActionOccurrence {
  ActionOccurrence({
    required this.id,
    required this.planId,
    required this.actionStableKey,
    required this.scheduledDate,
    required this.status,
    required this.title,
    this.scheduledTime,
    this.durationMin,
    this.domain = 'other',
    this.purpose,
    this.whyForYou,
    this.whyIsAiGuess = false,
    this.howSteps = const [],
    this.plannedQuantity,
    this.equipment,
    this.preparation,
    this.constraintNote,
    this.minimalVariant,
    this.cue,
    this.trackedMetrics = const [],
    this.lockedByUser = false,
    this.originId,
    this.isRest = false,
    this.hasConflict = false,
    this.movedCount = 0,
    this.events = const [],
    this.detailed = true,
  });

  final String id;
  final String planId;
  final String actionStableKey;
  final String scheduledDate;
  final String? scheduledTime;
  final int? durationMin;
  final String status;
  final String title;
  final String domain;
  final String? purpose;
  final String? whyForYou;
  final bool whyIsAiGuess;
  final List<Map<String, dynamic>> howSteps;
  final Map<String, dynamic>? plannedQuantity;
  final String? equipment;
  final String? preparation;
  final String? constraintNote;
  final String? minimalVariant;

  /// "Agar–unda" signali: qaysi vaziyatdan keyin bajariladi (masalan "Nonushtadan keyin").
  final String? cue;
  final List<Map<String, dynamic>> trackedMetrics;
  final bool lockedByUser;
  final String? originId;
  final bool isRest;
  final bool hasConflict;
  final int movedCount;
  final List<Map<String, dynamic>> events;

  /// Javob to'liq sessiya ko'rinishimi. Qisqa javob (eski server) keshdagi
  /// yo'riqnoma, miqdor va qaydlarni o'chirib yubormasligi kerak.
  final bool detailed;

  bool get isRecorded => events.isNotEmpty;

  static List<Map<String, dynamic>> _list(dynamic v) {
    if (v == null) return const [];
    final raw = v is String ? jsonDecode(v) : v;
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  static Map<String, dynamic>? _map(dynamic v) {
    if (v == null) return null;
    final raw = v is String ? jsonDecode(v) : v;
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  factory ActionOccurrence.fromJson(Map<String, dynamic> j) => ActionOccurrence(
        id: j['id'] as String,
        planId: j['plan_id'] as String,
        actionStableKey: j['action_stable_key'] as String,
        scheduledDate: j['scheduled_date'].toString().substring(0, 10),
        scheduledTime: (j['scheduled_time'] as String?)?.substring(0, 5),
        durationMin: j['duration_min'] as int?,
        status: j['status'] as String? ?? 'planned',
        title: j['title'] as String? ?? j['action_stable_key'] as String,
        domain: j['domain'] as String? ?? 'other',
        purpose: j['purpose'] as String?,
        whyForYou: j['why_for_you'] as String?,
        whyIsAiGuess: j['why_is_ai_guess'] == true,
        howSteps: _list(j['how_steps']),
        plannedQuantity: _map(j['planned_quantity']),
        equipment: j['equipment'] as String?,
        preparation: j['preparation'] as String?,
        constraintNote: j['constraint_note'] as String?,
        minimalVariant: j['minimal_variant'] as String?,
        cue: j['cue'] as String?,
        trackedMetrics: _list(j['tracked_metrics']),
        lockedByUser: j['locked_by_user'] == true,
        originId: j['origin_id'] as String?,
        isRest: j['is_rest'] == true,
        hasConflict: j['has_conflict'] == true,
        movedCount: j['moved_count'] as int? ?? 0,
        events: _list(j['events']),
        detailed: j.containsKey('how_steps') || j.containsKey('purpose'),
      );

  Map<String, dynamic> toCache() => {
        'id': id, 'plan_id': planId, 'action_stable_key': actionStableKey,
        'scheduled_date': scheduledDate, 'scheduled_time': scheduledTime,
        'duration_min': durationMin, 'status': status, 'title': title, 'domain': domain,
        'purpose': purpose, 'why_for_you': whyForYou, 'why_is_ai_guess': whyIsAiGuess ? 1 : 0,
        'how_steps': jsonEncode(howSteps),
        'planned_quantity': plannedQuantity == null ? null : jsonEncode(plannedQuantity),
        'equipment': equipment, 'preparation': preparation, 'constraint_note': constraintNote,
        'minimal_variant': minimalVariant, 'cue': cue, 'tracked_metrics': jsonEncode(trackedMetrics),
        'locked_by_user': lockedByUser ? 1 : 0, 'origin_id': originId,
        'is_rest': isRest ? 1 : 0, 'has_conflict': hasConflict ? 1 : 0,
        'moved_count': movedCount, 'events': jsonEncode(events),
      };

  factory ActionOccurrence.fromCache(Map<String, dynamic> r) => ActionOccurrence(
        id: r['id'] as String, planId: r['plan_id'] as String,
        actionStableKey: r['action_stable_key'] as String,
        scheduledDate: r['scheduled_date'] as String,
        scheduledTime: r['scheduled_time'] as String?,
        durationMin: r['duration_min'] as int?,
        status: r['status'] as String, title: r['title'] as String,
        domain: r['domain'] as String? ?? 'other',
        purpose: r['purpose'] as String?, whyForYou: r['why_for_you'] as String?,
        whyIsAiGuess: (r['why_is_ai_guess'] as int? ?? 0) == 1,
        howSteps: _list(r['how_steps']), plannedQuantity: _map(r['planned_quantity']),
        equipment: r['equipment'] as String?, preparation: r['preparation'] as String?,
        constraintNote: r['constraint_note'] as String?, minimalVariant: r['minimal_variant'] as String?,
        cue: r['cue'] as String?,
        trackedMetrics: _list(r['tracked_metrics']),
        lockedByUser: (r['locked_by_user'] as int? ?? 0) == 1,
        originId: r['origin_id'] as String?,
        isRest: (r['is_rest'] as int? ?? 0) == 1,
        hasConflict: (r['has_conflict'] as int? ?? 0) == 1,
        movedCount: r['moved_count'] as int? ?? 0,
        events: _list(r['events']),
      );
}

class PlanSummary {
  PlanSummary({required this.id, required this.title, required this.versionNo, this.goalTitle, this.goalStatus, this.priority = 3});
  final String id;
  final String title;
  final int versionNo;
  final String? goalTitle;
  final String? goalStatus;
  final int priority;

  factory PlanSummary.fromJson(Map<String, dynamic> j) => PlanSummary(
        id: j['id'] as String, title: j['title'] as String,
        versionNo: j['version_no'] as int? ?? 1,
        goalTitle: j['goal_title'] as String?, goalStatus: j['goal_status'] as String?,
        priority: j['priority'] as int? ?? 3,
      );
}

class ChangeProposal {
  ChangeProposal({
    required this.id, required this.planId, required this.title, required this.summary,
    required this.status, required this.origin, this.rationale, this.assumptions = const [],
    this.scope = 'future_occurrences', this.effectiveFrom, this.unverifiedClaims = const [],
    this.originClient,
  });
  final String id;
  final String planId;
  final String title;
  final String summary;
  final String status;
  final String origin;
  final String? originClient;
  final String? rationale;
  final List<String> assumptions;
  final String scope;
  final String? effectiveFrom;
  final List<Map<String, dynamic>> unverifiedClaims;

  bool get isStale => status == 'stale';

  factory ChangeProposal.fromJson(Map<String, dynamic> j) => ChangeProposal(
        id: j['id'] as String, planId: j['plan_id'] as String,
        title: j['title'] as String, summary: j['summary'] as String,
        status: j['status'] as String, origin: j['origin'] as String,
        originClient: j['origin_client'] as String?,
        rationale: j['rationale'] as String?,
        assumptions: (j['assumptions'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        scope: j['scope'] as String? ?? 'future_occurrences',
        effectiveFrom: j['effective_from']?.toString().substring(0, 10),
        unverifiedClaims: ActionOccurrence._list(j['unverified_claims']),
      );
}

/// Bajarilayotgan sessiyaning lokal holati. Ilova yopilsa ham tiklanadi.
class SessionDraft {
  SessionDraft({
    required this.occurrenceId,
    required this.startedAt,
    this.currentStep = 0,
    this.sets = const [],
    this.note,
    this.difficulty,
    this.sleepSegments = const [],
    this.updatedAt,
  });

  final String occurrenceId;
  final DateTime startedAt;
  final int currentStep;

  /// Har yondashuvning HAQIQIY natijasi (rejadagi miqdordan alohida).
  final List<Map<String, dynamic>> sets;
  final String? note;
  final int? difficulty;

  /// Uyqu bo'laklari (`start`, `end` ISO, `kind`) — saqlanmaguncha qoralamada turadi.
  final List<Map<String, dynamic>> sleepSegments;
  final DateTime? updatedAt;

  SessionDraft copyWith({
    int? currentStep,
    List<Map<String, dynamic>>? sets,
    String? note,
    int? difficulty,
    bool clearDifficulty = false,
    List<Map<String, dynamic>>? sleepSegments,
  }) =>
      SessionDraft(
        occurrenceId: occurrenceId, startedAt: startedAt,
        currentStep: currentStep ?? this.currentStep,
        sets: sets ?? this.sets, note: note ?? this.note,
        difficulty: clearDifficulty ? null : (difficulty ?? this.difficulty),
        sleepSegments: sleepSegments ?? this.sleepSegments,
        updatedAt: DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'occurrenceId': occurrenceId, 'startedAt': startedAt.toIso8601String(),
        'currentStep': currentStep, 'sets': sets, 'note': note, 'difficulty': difficulty,
        'sleepSegments': sleepSegments,
      };

  factory SessionDraft.fromJson(Map<String, dynamic> j) => SessionDraft(
        occurrenceId: j['occurrenceId'] as String,
        startedAt: DateTime.parse(j['startedAt'] as String),
        currentStep: j['currentStep'] as int? ?? 0,
        sets: (j['sets'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
        note: j['note'] as String?, difficulty: j['difficulty'] as int?,
        sleepSegments: (j['sleepSegments'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
      );
}

/// Server qabul qilmagan yozuv. Navbatdan chiqadi, lekin saqlanib qoladi.
class FailedRecord {
  FailedRecord({
    required this.id,
    required this.kind,
    required this.payload,
    required this.reason,
    required this.failedAt,
  });

  final int id;
  final String kind;
  final Map<String, dynamic> payload;
  final String reason;
  final DateTime failedAt;

  String get clientEventId => '${payload['clientEventId'] ?? ''}';
}

/// Serverga yuborilishi kutilayotgan yozuv.
class OutboxItem {
  OutboxItem({
    required this.id, required this.kind, required this.payload,
    required this.createdAt, this.attempts = 0, this.lastError,
  });
  final int id;
  final String kind;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int attempts;
  final String? lastError;
}
