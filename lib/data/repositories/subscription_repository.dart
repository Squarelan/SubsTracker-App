import '../../core/domain/subscription_icon.dart';
import '../../core/network/api_client.dart';
import '../models/reminder_rule.dart';
import '../models/subscription.dart';
import '../models/subscription_history.dart';

class IconConflictException implements Exception {
  const IconConflictException({
    required this.message,
    this.serverState,
    this.code = 'revision_conflict',
  });

  final String message;
  final SubscriptionIconState? serverState;
  final String code;

  @override
  String toString() => message;
}

class SubscriptionRepository {
  SubscriptionRepository(this.client);

  final ApiClient client;

  Future<List<Subscription>> list() async {
    final raw = await client.get('/api/subscriptions');
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Subscription.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Subscription> getById(String id) async {
    final raw = await client.get('/api/subscriptions/${Uri.encodeComponent(id)}');
    if (raw is! Map) {
      throw const ApiException(message: '订阅数据格式异常');
    }
    return Subscription.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<Subscription> create(Map<String, dynamic> payload) async {
    final raw = await client.post('/api/subscriptions', data: payload);
    if (raw is! Map || raw['success'] != true || raw['subscription'] is! Map) {
      throw ApiException(
        message: raw is Map ? (raw['message'] as String? ?? '创建失败') : '创建失败',
      );
    }
    return Subscription.fromJson(
      Map<String, dynamic>.from(raw['subscription'] as Map),
    );
  }

  Future<Subscription> update(String id, Map<String, dynamic> payload) async {
    final raw = await client.put(
      '/api/subscriptions/${Uri.encodeComponent(id)}',
      data: payload,
    );
    if (raw is! Map || raw['success'] != true || raw['subscription'] is! Map) {
      throw ApiException(
        message: raw is Map ? (raw['message'] as String? ?? '更新失败') : '更新失败',
      );
    }
    return Subscription.fromJson(
      Map<String, dynamic>.from(raw['subscription'] as Map),
    );
  }

  Future<void> delete(String id) async {
    final raw =
        await client.delete('/api/subscriptions/${Uri.encodeComponent(id)}');
    if (raw is Map && raw['success'] == false) {
      throw ApiException(message: raw['message'] as String? ?? '删除失败');
    }
  }

  Future<SubscriptionHistoryPage> listHistory({
    required String state, // 'archived' | 'trashed'
    String? cursor,
    String? query,
    int limit = 30,
  }) async {
    final qp = <String, dynamic>{
      'state': state,
      'limit': limit,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
    };
    final raw = await client.get('/api/subscription-history', queryParameters: qp);
    if (raw is! Map) {
      throw const ApiException(message: '历史数据格式异常');
    }
    return SubscriptionHistoryPage.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<Subscription> restore(
    String id, {
    required int expectedRevision,
    required String mutationId,
  }) async {
    final raw = await client.post(
      '/api/subscriptions/${Uri.encodeComponent(id)}/restore',
      data: {
        'expectedRevision': expectedRevision,
        'mutationId': mutationId,
      },
    );
    if (raw is! Map || raw['success'] != true || raw['subscription'] is! Map) {
      throw ApiException(
        message: raw is Map ? (raw['message'] as String? ?? '恢复失败') : '恢复失败',
      );
    }
    return Subscription.fromJson(
      Map<String, dynamic>.from(raw['subscription'] as Map),
    );
  }

  Future<Subscription> renew(
    String id, {
    String? paymentDate,
    double? amount,
    int periodMultiplier = 1,
    String? note,
  }) async {
    final raw = await client.post(
      '/api/subscriptions/${Uri.encodeComponent(id)}/renew',
      data: {
        'paymentDate': ?paymentDate,
        'amount': ?amount,
        'periodMultiplier': periodMultiplier,
        if (note != null && note.isNotEmpty) 'note': note,
      },
    );
    if (raw is! Map || raw['success'] != true || raw['subscription'] is! Map) {
      throw ApiException(
        message: raw is Map ? (raw['message'] as String? ?? '续订失败') : '续订失败',
      );
    }
    return Subscription.fromJson(
      Map<String, dynamic>.from(raw['subscription'] as Map),
    );
  }

  Future<void> toggleStatus(String id, bool isActive) async {
    final raw = await client.post(
      '/api/subscriptions/${Uri.encodeComponent(id)}/toggle-status',
      data: {'isActive': isActive},
    );
    if (raw is Map && raw['success'] == false) {
      throw ApiException(message: raw['message'] as String? ?? '状态切换失败');
    }
  }

  Future<String> testNotify(String id) async {
    final raw = await client.post(
      '/api/subscriptions/${Uri.encodeComponent(id)}/test-notify',
    );
    if (raw is Map) {
      if (raw['success'] == false) {
        throw ApiException(message: raw['message'] as String? ?? '测试发送失败');
      }
      return raw['message'] as String? ?? '测试通知发送成功';
    }
    return '测试通知发送成功';
  }

  Future<void> acknowledgeRule(String subId, String ruleId) async {
    final raw = await client.post(
      '/api/subscriptions/${Uri.encodeComponent(subId)}/acknowledge/${Uri.encodeComponent(ruleId)}',
    );
    if (raw is Map && raw['success'] == false) {
      throw ApiException(message: raw['message'] as String? ?? '确认失败');
    }
  }

  Future<List<ReminderRule>> getReminders(String subId) async {
    final raw = await client.get(
      '/api/subscriptions/${Uri.encodeComponent(subId)}/reminders',
    );
    if (raw is! Map || raw['rules'] is! List) return const [];
    return (raw['rules'] as List)
        .whereType<Map>()
        .map((e) => ReminderRule.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> applyPresetReminders(String subId) async {
    await client.post(
      '/api/subscriptions/${Uri.encodeComponent(subId)}/reminders',
      data: const {'preset': true},
    );
  }

  Future<List<ReminderRule>> replaceReminders(
    String subId,
    List<ReminderRule> rules,
  ) async {
    final raw = await client.put(
      '/api/subscriptions/${Uri.encodeComponent(subId)}/reminders',
      data: {'rules': rules.map((r) => r.toJson()).toList()},
    );
    if (raw is! Map || raw['success'] == false) {
      throw ApiException(
        message: raw is Map ? (raw['message'] as String? ?? '保存提醒规则失败') : '保存提醒规则失败',
      );
    }
    final list = raw['rules'];
    if (list is! List) return rules;
    return list
        .whereType<Map>()
        .map((e) => ReminderRule.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<ReminderRule> updateReminderRule(
    String subId,
    String ruleId,
    Map<String, dynamic> payload,
  ) async {
    final raw = await client.put(
      '/api/subscriptions/${Uri.encodeComponent(subId)}/reminders/${Uri.encodeComponent(ruleId)}',
      data: payload,
    );
    if (raw is! Map || raw['success'] == false || raw['rule'] is! Map) {
      throw ApiException(
        message: raw is Map ? (raw['message'] as String? ?? '更新提醒规则失败') : '更新提醒规则失败',
      );
    }
    return ReminderRule.fromJson(
      Map<String, dynamic>.from(raw['rule'] as Map),
    );
  }

  Future<void> deleteReminderRule(String subId, String ruleId) async {
    final raw = await client.delete(
      '/api/subscriptions/${Uri.encodeComponent(subId)}/reminders/${Uri.encodeComponent(ruleId)}',
    );
    if (raw is Map && raw['success'] == false) {
      throw ApiException(message: raw['message'] as String? ?? '删除提醒规则失败');
    }
  }

  Future<void> createCategory(String name) async {
    final raw = await client.post(
      '/api/categories',
      data: {'name': name.trim()},
    );
    if (raw is Map && raw['success'] == false) {
      throw ApiException(message: raw['message'] as String? ?? '新增分类失败');
    }
  }

  Future<void> updatePayment(
    String subId,
    String paymentId,
    Map<String, dynamic> payload,
  ) async {
    final raw = await client.put(
      '/api/subscriptions/${Uri.encodeComponent(subId)}/payments/${Uri.encodeComponent(paymentId)}',
      data: payload,
    );
    if (raw is Map && raw['success'] == false) {
      throw ApiException(message: raw['message'] as String? ?? '更新支付记录失败');
    }
  }

  Future<void> deletePayment(String subId, String paymentId) async {
    final raw = await client.delete(
      '/api/subscriptions/${Uri.encodeComponent(subId)}/payments/${Uri.encodeComponent(paymentId)}',
    );
    if (raw is Map && raw['success'] == false) {
      throw ApiException(message: raw['message'] as String? ?? '删除支付记录失败');
    }
  }

  Future<SubscriptionIconState> getIcon(String subId) async {
    final raw = await client.get(
      '/api/subscriptions/${Uri.encodeComponent(subId)}/icon',
    );
    if (raw is! Map) {
      throw const ApiException(message: '图标数据格式异常');
    }
    final state = SubscriptionIconState.tryParse(raw['iconState'] ?? raw);
    if (state == null) {
      throw const ApiException(message: '图标状态解析失败');
    }
    return state;
  }

  Future<SubscriptionIconState> putIcon(
    String subId, {
    required int expectedRevision,
    required String mutationId,
    required SubscriptionIconPreference icon,
  }) async {
    final check = validateSubscriptionIconPreference(icon.toJson());
    if (!check.valid) {
      throw ApiException(message: check.error ?? '图标参数无效');
    }
    try {
      final raw = await client.put(
        '/api/subscriptions/${Uri.encodeComponent(subId)}/icon',
        data: {
          'expectedRevision': expectedRevision,
          'mutationId': mutationId,
          'icon': check.preference!.toJson(),
        },
      );
      if (raw is! Map || raw['success'] == false) {
        throw ApiException(
          message:
              raw is Map ? (raw['message'] as String? ?? '保存图标失败') : '保存图标失败',
        );
      }
      final state = SubscriptionIconState.tryParse(raw['iconState'] ?? raw);
      if (state == null) {
        throw const ApiException(message: '保存图标响应格式异常');
      }
      return state;
    } on ApiException catch (e) {
      if (e.statusCode == 409) {
        final data = e.responseData is Map
            ? Map<String, dynamic>.from(e.responseData as Map)
            : const <String, dynamic>{};
        final serverState = SubscriptionIconState.tryParse(
          data['iconState'] ?? data['current'],
        );
        throw IconConflictException(
          message: e.message.isNotEmpty ? e.message : '图标已被其他设备更新',
          serverState: serverState,
          code: data['code'] as String? ?? 'revision_conflict',
        );
      }
      rethrow;
    }
  }
}
