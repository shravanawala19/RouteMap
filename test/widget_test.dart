import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:routemap/main.dart';

void main() {
  testWidgets('RouteMapApp renders HomeShell with Record, Routes, Settings tabs',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(child: RouteMapApp()));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Record'), findsAtLeastNWidgets(1));
    expect(find.text('Routes'), findsAtLeastNWidgets(1));
    expect(find.text('Settings'), findsAtLeastNWidgets(1));
  });
}
