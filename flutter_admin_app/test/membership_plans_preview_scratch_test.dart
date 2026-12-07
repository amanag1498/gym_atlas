import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:flutter_admin_app/core/models/session_models.dart';
import 'package:flutter_admin_app/core/network/api_client.dart';
import 'package:flutter_admin_app/core/theme/app_theme.dart';
import 'package:flutter_admin_app/features/admin/admin_repository.dart';
import 'package:flutter_admin_app/features/admin/membership_plans_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

class _CatalogRepository extends AdminRepository {
  _CatalogRepository()
    : super(ApiClient(token: 'test-token', onUnauthorized: () async {}));

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) async {
    final items = switch (path) {
      '/gym/membership-plans' => [
        {
          'id': 1,
          'name': 'Strength Unlimited',
          'branch_id': 2,
          'status': 'active',
          'billing_type': 'paid',
          'billing_period': 'month',
          'plan_price': '2499',
          'joining_fee': '499',
          'duration_days': 30,
          'pt_included': true,
          'member_memberships_count': 37,
          'active_subscriptions_count': 12,
          'description': 'Unlimited gym access and one coaching session.',
        },
        {
          'id': 2,
          'name': 'Starter Pass',
          'status': 'inactive',
          'billing_type': 'free',
          'billing_period': 'week',
          'duration_days': 7,
        },
      ],
      '/gym/branches' => [
        {'id': 2, 'name': 'Downtown'},
      ],
      _ => throw ArgumentError.value(path),
    };
    return PaginatedResponse(
      items: items,
      currentPage: 1,
      lastPage: 1,
      total: items.length,
    );
  }

  @override
  Future<Map<String, dynamic>> fetchGymProfile() async => {'id': 10};
}

final _previewKey = GlobalKey();

Future<void> _pumpCatalog(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(375, 850));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    RepaintBoundary(key: _previewKey, child: MaterialApp(
      theme: AppTheme.build(),
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GymMembershipPlansWorkspace(
              appUser: AppUser.fromJson({
                'active_role': 'gym_owner',
                'roles': ['gym_owner'],
                'permissions': ['membership_plan.manage'],
              }),
              repository: _CatalogRepository(),
            ),
          ),
        ),
      ),
    ),
    ),
  );
  await tester.pumpAndSettle();
}


Future<void> _capture(WidgetTester tester, String name) async {
  final boundary = _previewKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    File('/tmp/gym-plan-' + name + '.png').writeAsBytesSync(bytes.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  testWidgets('preview catalog and sheets', (tester) async {
    await tester.runAsync(() async {
      final outfit = FontLoader('Outfit');
      for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        outfit.addFont(rootBundle.load('assets/fonts/Outfit-' + weight + '.ttf'));
      }
      await outfit.load();
      final icons = FontLoader('MaterialIcons');
      icons.addFont(File('/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf').readAsBytes().then(ByteData.sublistView));
      await icons.load();
    });
    await _pumpCatalog(tester);
    await _capture(tester, 'catalog');
    await tester.tap(find.text('Strength Unlimited'));
    await tester.pumpAndSettle();
    await _capture(tester, 'details');
    await tester.tap(find.text('Edit plan'));
    await tester.pumpAndSettle();
    await _capture(tester, 'edit');
  });
}
