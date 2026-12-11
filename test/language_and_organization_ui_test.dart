import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/l10n/app_language.dart';
import 'package:myapp/l10n/translations.dart';
import 'package:myapp/main.dart';
import 'package:myapp/notifications/notification_service.dart';
import 'package:myapp/notifications/notification_screens.dart';
import 'package:myapp/organizations/organization_service.dart';
import 'package:myapp/organizations/organization_screen.dart';

import 'widget_test.dart' show FakeAuthService, FakeNotificationService;

class _Store implements LanguageStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String code) async {
    value = code;
  }
}

class _Auth extends FakeAuthService {
  String? language;
  @override
  Future<void> setLanguageCode(String code) async {
    language = code;
  }
}

class _User extends Fake implements User {
  @override
  String get uid => 'member';
  @override
  String get email => 'member@example.com';
  @override
  String get displayName => '我的名字';
}

class _SignedAuth extends _Auth {
  int roleChecks = 0;
  @override
  Stream<User?> get authStateChanges => Stream.value(_User());
  @override
  Future<bool> isAdmin(User user) async {
    roleChecks++;
    return false;
  }
}

class _Notifications extends FakeNotificationService {
  @override
  Stream<List<InboxNotification>> watchInbox(String userId) => Stream.value([
    InboxNotification(
      id: 'unit:school:report',
      title: 'New report in your organization',
      body: '学生填写的内容',
      senderEmail: 'SafeSpot',
      createdAt: DateTime(2026, 11, 4),
      readAt: null,
      organizationId: 'school',
      reportId: 'report',
      incidentType: 'fire',
      location: const LatLng(34, -118),
    ),
  ]);
}

class _Organizations implements OrganizationService {
  @override
  Future<void> setArea({
    required String organizationId,
    required LatLng center,
    required double radiusMeters,
  }) async {}
  final changes = StreamController<String?>.broadcast();
  String? selected;
  String? user;
  String? createdName;
  final previous = <Organization>[];
  static const catalog = [
    Organization(id: 'school-a', name: 'Lincoln School'),
    Organization(id: 'school-b', name: '另一所学校'),
  ];
  @override
  Stream<List<Organization>> watchOrganizations({String? userId}) =>
      Stream.value(catalog);
  @override
  Stream<List<Organization>> watchPreviousOrganizations(String userId) async* {
    yield [...previous];
    yield* changes.stream.map((_) => [...previous]);
  }

  @override
  Future<void> removeFromMyOrganizations({
    required String userId,
    required String organizationId,
    required bool leaveIfCurrent,
  }) async {
    previous.removeWhere((unit) => unit.id == organizationId);
    if (leaveIfCurrent && selected == organizationId) selected = null;
    changes.add(selected);
  }

  @override
  Stream<String?> watchSelection(String userId) async* {
    yield selected;
    yield* changes.stream;
  }

  @override
  Future<void> selectOrganization({
    required String userId,
    required String? organizationId,
    Organization? mapPlace,
  }) async {
    user = userId;
    if (selected != organizationId && organizationId != null) {
      previous.removeWhere((unit) => unit.id == organizationId);
      previous.addAll(catalog.where((unit) => unit.id == selected));
    }
    selected = organizationId;
    changes.add(selected);
  }

  @override
  Future<String> createOrganization({
    required String name,
    required String creatorId,
  }) async {
    createdName = name;
    return organizationKey(name);
  }
}

void main() {
  test(
    'translation templates preserve values and translate nested incident names',
    () {
      expect(translate('Reported: Fire', 'zh'), '举报：火灾');
      expect(
        translate('Reported: 2026-11-04 12:30 · Extensions: 2', 'es'),
        'Reporte: 2026-11-04 12:30 · Ampliaciones: 2',
      );
      expect(
        translate('Expires: 2026-11-04 13:30', 'zh'),
        '到期时间：2026-11-04 13:30',
      );
      expect(
        translate(
          'Please wait 60 seconds before requesting another email. Check your inbox and spam folder first.',
          'es',
        ),
        contains('60 segundos'),
      );
    },
  );

  test(
    'all catalog entries have both translations and matching placeholders',
    () {
      Set<String> placeholders(String value) =>
          RegExp(r'\{\w+\}').allMatches(value).map((m) => m.group(0)!).toSet();
      for (final entry in translations.entries) {
        expect(entry.value.$1.trim(), isNotEmpty, reason: entry.key);
        expect(entry.value.$2.trim(), isNotEmpty, reason: entry.key);
        expect(
          placeholders(entry.value.$1),
          placeholders(entry.key),
          reason: entry.key,
        );
        expect(
          placeholders(entry.value.$2),
          placeholders(entry.key),
          reason: entry.key,
        );
      }
    },
  );

  test('language choice loads and persists supported values', () async {
    final store = _Store()..value = 'es';
    final language = AppLanguage(store: store);
    await language.load();
    expect(language.code, 'es');
    language.choose('zh');
    await Future<void>.delayed(Duration.zero);
    expect(store.value, 'zh');
    language.choose('invalid');
    expect(language.code, 'zh');
    language.dispose();
  });

  test(
    'organization names canonicalize whitespace/case and accept Chinese names',
    () {
      expect(
        organizationKey('  Lincoln   School  '),
        organizationKey('lincoln school'),
      );
      expect(organizationKey('我的学校'), isNotEmpty);
      expect(() => organizationKey('a'), throwsArgumentError);
    },
  );

  testWidgets(
    'login changes between all three languages without losing entered text',
    (tester) async {
      final store = _Store();
      final language = AppLanguage(store: store);
      final auth = _Auth();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        language.dispose();
      });
      await tester.pumpWidget(
        MyApp(
          authService: auth,
          notificationService: FakeNotificationService(),
          language: language,
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'keep@example.com',
      );
      await tester.ensureVisible(find.byKey(const Key('language-picker')));
      await tester.tap(find.byKey(const Key('language-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('中文').last);
      await tester.pumpAndSettle();
      expect(find.text('欢迎回来'), findsOneWidget);
      expect(find.text('使用 Google 继续'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .decoration!
            .labelText,
        '电子邮箱',
      );
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text,
        'keep@example.com',
      );
      expect(auth.language, 'zh');
      expect(store.value, 'zh');
      await tester.ensureVisible(find.byKey(const Key('language-picker')));
      await tester.tap(find.byKey(const Key('language-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Español').last);
      await tester.pumpAndSettle();
      expect(find.text('Bienvenido de nuevo'), findsOneWidget);
      expect(find.text('Continuar con Google'), findsOneWidget);
      expect(auth.language, 'es');
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text,
        'keep@example.com',
      );
    },
  );

  for (final admin in [false, true]) {
    testWidgets(
      '${admin ? 'manager' : 'student'} can remove a former organization after switching',
      (tester) async {
        final service = _Organizations()..selected = 'school-a';
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await service.changes.close();
        });
        await tester.pumpWidget(
          MaterialApp(
            home: OrganizationScreen(
              service: service,
              userId: 'member',
              isAdmin: admin,
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        Finder keyed(String key) => find.byKey(Key(key));
        await tap(find.text('Choose another organization'));
        await tap(keyed('organization-school-b'));
        expect(find.text('Previous organizations'), findsOneWidget);
        await tap(keyed('remove-organization-school-a'));
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Lincoln School'),
          ),
          findsOneWidget,
        );
        await tap(find.text('Cancel'));
        expect(service.previous.single.id, 'school-a');
        await tap(keyed('remove-organization-school-a'));
        await tap(keyed('confirm-remove-organization'));
        expect(service.selected, 'school-b');
        expect(find.text('Previous organizations'), findsNothing);
        expect(keyed('remove-organization-school-a'), findsNothing);
        await tap(find.text('Choose another organization'));
        expect(keyed('organization-school-a'), findsOneWidget);
        await tap(keyed('remove-organization-school-b'));
        await tap(keyed('confirm-remove-organization'));
        expect(service.selected, isNull);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      '${admin ? 'manager' : 'student'} can select and leave an organization',
      (tester) async {
        final service = _Organizations();
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await service.changes.close();
        });
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: OrganizationScreen(
              service: service,
              userId: 'member',
              isAdmin: admin,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('选择所属单位'), findsOneWidget);
        expect(
          find.byKey(const Key('add-organization')),
          admin ? findsOneWidget : findsNothing,
        );
        await tester.tap(find.byKey(const Key('organization-school-a')));
        await tester.pumpAndSettle();
        expect(service.selected, 'school-a');
        expect(service.user, 'member');
        await tester.tap(find.byKey(const Key('organization-none')));
        await tester.pumpAndSettle();
        expect(service.selected, isNull);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'signed-in language changes preserve the profile and organization page',
    (tester) async {
      final auth = _SignedAuth();
      final service = _Organizations();
      final language = AppLanguage();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        language.dispose();
        await service.changes.close();
      });
      await tester.pumpWidget(
        MyApp(
          authService: auth,
          notificationService: FakeNotificationService(),
          organizationService: service,
          language: language,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(BottomNavigationBar),
          matching: find.text('Profile'),
        ),
      );
      await tester.pumpAndSettle();
      language.choose('es');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<BottomNavigationBar>(find.byType(BottomNavigationBar))
            .currentIndex,
        2,
      );
      expect(find.text('Organización / centro educativo'), findsOneWidget);
      expect(find.text('我的名字'), findsOneWidget);
      expect(auth.roleChecks, 1);
      await tester.tap(find.byKey(const Key('profile-organization')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('organization-school-a')));
      await tester.pumpAndSettle();
      language.choose('zh');
      await tester.pumpAndSettle();
      expect(find.byType(OrganizationScreen), findsOneWidget);
      expect(find.text('选择所属单位'), findsOneWidget);
      expect(service.selected, 'school-a');
      expect(auth.roleChecks, 1);
    },
  );

  testWidgets('manager creates and automatically selects a school', (
    tester,
  ) async {
    final service = _Organizations();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await service.changes.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: OrganizationScreen(
          service: service,
          userId: 'manager',
          isAdmin: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-organization')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('organization-name')), '我的学校');
    await tester.tap(find.byKey(const Key('create-organization')));
    await tester.pumpAndSettle();
    expect(service.createdName, '我的学校');
    expect(service.selected, organizationKey('我的学校'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'organization notification translates labels and opens report coordinates',
    (tester) async {
      LatLng? target;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('es'),
          supportedLocales: const [Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: InboxScreen(
            notificationService: _Notifications(),
            user: _User(),
            onShowReportOnMap: (point) => target = point,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nuevo reporte en tu organización'), findsOneWidget);
      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();
      expect(find.text('学生填写的内容'), findsOneWidget);
      expect(find.text('Reporte: Incendio'), findsOneWidget);
      await tester.tap(find.text('Ver reporte en el mapa'));
      await tester.pumpAndSettle();
      expect(target, const LatLng(34, -118));
      expect(tester.takeException(), isNull);
    },
  );
}
