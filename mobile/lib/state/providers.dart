import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/api_client.dart';
import '../data/local_db.dart';
import '../data/repository.dart';
import '../domain/models.dart';
import 'navigation.dart';
import 'settings.dart';

final localDbProvider = Provider<LocalDb>((_) => throw UnimplementedError('main.dart da override qilinadi'));

final apiClientProvider = Provider<ApiClient>((ref) {
  final s = ref.watch(settingsProvider);
  // `ref` emas, notifier ushlanadi: kechikkan 401 yopilgan provider ustida ishlamasin.
  final settings = ref.read(settingsProvider.notifier);
  final client = ApiClient(
    baseUrl: s.baseUrl,
    token: s.token,
    // Lokal baza va navbat saqlanadi: xuddi shu hisob bilan qayta kirilsa qaydlar yuboriladi.
    onUnauthorized: () {
      if (!settings.signedIn) return;
      settings.setToken(null);
      final builder = signedOutScreen;
      if (builder != null) {
        rootNavigatorKey.currentState?.pushAndRemoveUntil(MaterialPageRoute<void>(builder: builder), (_) => false);
      }
      rootMessengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('Sessiya tugadi. Iltimos, qayta kiring.')),
      );
    },
  );
  ref.onDispose(client.close);
  return client;
});

final repositoryProvider = Provider<Repository>((ref) {
  return Repository(api: ref.watch(apiClientProvider), db: ref.watch(localDbProvider));
});

/// Bugungi sana (qurilmaning mahalliy vaqti).
String todayIso() {
  final n = DateTime.now();
  return '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

String isoOf(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

final selectedDateProvider = StateProvider<String>((_) => todayIso());

final todayOccurrencesProvider = FutureProvider.autoDispose.family<List<ActionOccurrence>, String>((ref, date) {
  return ref.watch(repositoryProvider).today(date);
});

final syncStatusProvider = FutureProvider.autoDispose<SyncStatus>((ref) {
  return ref.watch(repositoryProvider).status();
});

final plansProvider = FutureProvider.autoDispose<List<PlanSummary>>((ref) {
  return ref.watch(repositoryProvider).plans();
});

final planDetailProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>((ref, planId) {
  return ref.watch(repositoryProvider).planDetail(planId);
});

final pendingProposalsProvider = FutureProvider.autoDispose<List<ChangeProposal>>((ref) {
  return ref.watch(repositoryProvider).proposals(status: 'pending');
});

final allProposalsProvider = FutureProvider.autoDispose<List<ChangeProposal>>((ref) {
  return ref.watch(repositoryProvider).proposals();
});

final aiStatusProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) {
  return ref.watch(repositoryProvider).aiStatus();
});

final statsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String?>((ref, planId) {
  return ref.watch(repositoryProvider).stats(planId: planId);
});

final minimalChoicesProvider = FutureProvider.autoDispose<Map<String, String>>((ref) {
  return ref.watch(localDbProvider).minimalChoices();
});

final sessionDraftsProvider = FutureProvider.autoDispose<List<SessionDraft>>((ref) {
  return ref.watch(localDbProvider).allDrafts();
});
