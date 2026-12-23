import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vps_pilot/main.dart';

void main() {
  testWidgets('VPS Pilot renders home shell with preset commands',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: VpsPilotApp()));
    await tester.pumpAndSettle();

    expect(find.text('VPS Pilot'), findsOneWidget);
    expect(find.text('发布 Astro 博客'), findsOneWidget);
  });
}
