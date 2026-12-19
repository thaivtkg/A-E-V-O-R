import 'package:aevor/main.dart';
import 'package:aevor/providers/session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class OfflineSession extends Session {
  @override
  Future<void> start() async {
    initialized = true;
    state = 'unpaired';
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'Pairing and offline files are reachable at compact width without overflow',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sessionProvider.overrideWith((_) => OfflineSession())],
          child: const Aevor(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Quét mã ghép nối'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.download_outlined).last);
      await tester.pumpAndSettle();
      expect(find.textContaining('ngoại tuyến'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
