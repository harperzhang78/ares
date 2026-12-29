import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/chat_view.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<({NgChatController chat, List<Map<String, dynamic>> answers})> pump(
    WidgetTester tester, {
    required List<Map<String, dynamic>> fields,
  }) async {
    tester.view.physicalSize = const Size(400, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final prefs = await SharedPreferences.getInstance();
    final connection = SavedConnection(
      id: 'c1',
      label: 'Home',
      host: '127.0.0.1',
      port: 9,
      apiKey: 'k',
      desktopGatewayUrl: 'http://127.0.0.1:9',
      singleLogin: true,
      signInMethod: 'none',
    );
    final gateway = NextGenGateway(connection);
    final chat = NgChatController(gateway, sessionId: 'stored', title: 'Chat')
      ..runtimeId = 'stored';
    chat.debugApplyHistory(const []);
    addTearDown(() {
      chat.dispose();
      gateway.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: NgScope(
          connManager: ConnectionManager(prefs),
          gateway: gateway,
          connections: [connection],
          switchTo: (_) async {},
          addGateway: () async {},
          signOut: (_) async {},
          reload: () async {},
          signInAgain: () async {},
          child: NgChatView(chat: chat),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final answers = <Map<String, dynamic>>[];
    gateway.debugRequest(
      GatewayServerRequest.synthetic(
        id: 'vf-ui-1',
        method: 'vault.fields',
        params: {
          'session_id': 'stored',
          'site': 'portal.example.com',
          'origin': 'https://portal.example.com',
          'fields': fields,
        },
        respond: (result) {
          answers.add(result);
          return true;
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return (chat: chat, answers: answers);
  }

  testWidgets(
    'vault.fields renders obscured inputs, gates required fields, and submits JSON',
    (tester) async {
      final o = await pump(
        tester,
        fields: [
          {
            'ref': 'user',
            'label': 'User ID',
            'masked': false,
            'required': true,
          },
          {'ref': 'pin', 'label': 'PIN', 'masked': true, 'required': true},
          {'ref': 'note', 'label': 'Note', 'masked': false, 'required': false},
        ],
      );

      expect(o.chat.request?.kind, NgRequestKind.vaultFields);
      expect(
        find.text('Fill in the form for portal.example.com'),
        findsOneWidget,
      );
      expect(find.text('https://portal.example.com'), findsOneWidget);

      final userField = tester.widget<NgField>(
        find.byKey(const ValueKey('vault-field-0')),
      );
      final pinField = tester.widget<NgField>(
        find.byKey(const ValueKey('vault-field-1')),
      );
      final noteField = tester.widget<NgField>(
        find.byKey(const ValueKey('vault-field-2')),
      );
      expect(userField.label, 'User ID');
      expect(userField.obscure, isFalse);
      expect(pinField.label, 'PIN');
      expect(pinField.obscure, isTrue);
      expect(noteField.label, 'Note');
      expect(noteField.obscure, isFalse);

      FilledButton submitButton() => tester.widget<FilledButton>(
        find.byKey(const ValueKey('vault-fields-submit')),
      );

      // Disabled while required fields are empty.
      expect(submitButton().onPressed, isNull);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('vault-field-0')),
          matching: find.byType(TextField),
        ),
        'alice',
      );
      await tester.pump();
      // Still disabled because PIN is required and empty.
      expect(submitButton().onPressed, isNull);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('vault-field-1')),
          matching: find.byType(TextField),
        ),
        '9876',
      );
      await tester.pump();
      // Enabled once all required fields are filled (optional Note left empty).
      expect(submitButton().onPressed, isNotNull);

      await tester.tap(find.byKey(const ValueKey('vault-fields-submit')));
      await tester.pump();

      expect(o.answers, hasLength(1));
      expect(jsonDecode(o.answers.single['value'] as String), {
        'user': 'alice',
        'pin': '9876',
        'note': '',
      });
      expect(o.chat.request, isNull);
      expect(o.chat.items, isEmpty);
    },
  );

  testWidgets('vault.fields cancel declines with empty string', (tester) async {
    final o = await pump(
      tester,
      fields: [
        {'ref': 'pin', 'label': 'PIN', 'masked': true, 'required': true},
      ],
    );

    await tester.tap(find.byKey(const ValueKey('vault-fields-cancel')));
    await tester.pump();

    expect(o.answers, [
      {'value': ''},
    ]);
    expect(o.chat.request, isNull);
  });
}
