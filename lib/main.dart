import 'package:material_ui/material_ui.dart';

import 'data/repositories/local_acp_repository.dart';
import 'data/repositories/studio_mcp_repository.dart';
import 'data/services/acp_stdio_service.dart';
import 'data/services/mcp_http_service.dart';
import 'ui/core/theme/studio_theme.dart';
import 'ui/features/studio/view_models/studio_shell_view_model.dart';
import 'ui/features/studio/views/studio_shell_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AiKitStudioApp());
}

class AiKitStudioApp extends StatefulWidget {
  const AiKitStudioApp({
    super.key,
    this.viewModel,
    this.autoRestoreMcp = true,
  });

  final StudioShellViewModel? viewModel;
  final bool autoRestoreMcp;

  @override
  State<AiKitStudioApp> createState() => _AiKitStudioAppState();
}

class _AiKitStudioAppState extends State<AiKitStudioApp> {
  late final StudioShellViewModel _vm;
  late final bool _ownsVm;

  @override
  void initState() {
    super.initState();
    if (widget.viewModel != null) {
      _vm = widget.viewModel!;
      _ownsVm = false;
    } else {
      _vm = StudioShellViewModel(
        mcpRepository: StudioMcpRepository(service: McpHttpService()),
        acpRepository: LocalAcpRepository(service: AcpStdioService()),
      );
      _ownsVm = true;
      if (widget.autoRestoreMcp) {
        _vm.restoreSavedMcpSession();
      }
    }
  }

  @override
  void dispose() {
    if (_ownsVm) {
      _vm.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final prefs = _vm.uiPreferences;
        return MaterialApp(
          title: 'AI Kit Studio',
          debugShowCheckedModeBanner: false,
          theme: StudioTheme.light(prefs: prefs),
          darkTheme: StudioTheme.dark(prefs: prefs),
          themeMode: prefs.darkMode ? ThemeMode.dark : ThemeMode.light,
          home: StudioShellView(viewModel: _vm),
        );
      },
    );
  }
}
