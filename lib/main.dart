import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'screens/pdf_reader_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  pdfrxFlutterInitialize();
  runApp(const OcrPdfReaderApp());
}

class OcrPdfReaderApp extends StatelessWidget {
  const OcrPdfReaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PDF Reader OCR',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0E1016),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF635BFF),
          secondary: Color(0xFF8EA2FF),
          surface: Color(0xFF15171F),
        ),
      ),
      home: const PdfReaderScreen(),
    );
  }
}
