import 'package:kurs_converter/app.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final services = AppServices.createDefault();
  await services.localeService.init();
  await services.pinService.ensureInitialized();
  await services.vaultStorageService.init();
  await services.fileVaultService.init();
  await services.exchangeRateService.init();
  await services.hiddenAppsService.init();

  runApp(KursConverterApp(services: services));
}
