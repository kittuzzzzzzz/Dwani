import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../services/lossless_module_service.dart';

Future<void> showLosslessModuleConfigDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _LosslessModuleConfigDialog(),
  );
}

class _LosslessModuleConfigDialog extends StatefulWidget {
  const _LosslessModuleConfigDialog();

  @override
  State<_LosslessModuleConfigDialog> createState() =>
      _LosslessModuleConfigDialogState();
}

class _LosslessModuleConfigDialogState
    extends State<_LosslessModuleConfigDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _urlController;
  late final TextEditingController _authController;
  late bool _enabled;
  bool _testing = false;
  LosslessModuleTestResult? _testResult;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final mod = LosslessModuleService.instance;
    _nameController = TextEditingController(text: mod.moduleName);
    _urlController = TextEditingController(text: mod.endpointUrl);
    _authController = TextEditingController(text: mod.authHeader);
    _enabled = mod.enabled || mod.endpointUrl.isEmpty;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _authController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _validationError = null;
      _testResult = null;
    });
    final res = await LosslessModuleService.instance.testConnection(
      endpointUrlOverride: _urlController.text,
      authHeaderOverride: _authController.text,
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = res;
    });
  }

  Future<void> _save() async {
    final normalized = LosslessModuleService.normalizeEndpointUrl(
      _urlController.text,
    );
    if (_enabled && !LosslessModuleService.isValidHttpUrl(normalized)) {
      setState(() {
        _validationError =
            'Enter a valid http:// or https:// module endpoint URL.';
      });
      return;
    }
    await context.read<DwaniSettingsProvider>().setLosslessModuleConfig(
          enabled: _enabled && normalized.isNotEmpty,
          moduleName: _nameController.text,
          endpointUrl: normalized,
          authHeader: _authController.text,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Hi-Res Lossless Module'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Resolve FLAC, ALAC, or WAV streams from your configured module. Automatically falls back to YouTube Music when unavailable.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Enable Module Source'),
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Module Name',
                  hintText: LosslessModuleService.defaultModuleName,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _urlController,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Module Endpoint URL',
                  hintText:
                      'https://module.example/stream?videoId={videoId}&format={format}',
                  helperText:
                      'Supports JSON or direct FLAC/ALAC/WAV URLs and {videoId}, {title}, {artist}, {format} placeholders',
                  helperMaxLines: 2,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _authController,
                decoration: const InputDecoration(
                  labelText: 'Auth Token / Header (Optional)',
                  hintText: 'Bearer token or X-API-Key: value',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_validationError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _validationError!,
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (_testResult != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (_testResult!.ok
                            ? Colors.green
                            : theme.colorScheme.error)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _testResult!.message,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _testResult!.ok
                          ? Colors.greenAccent.shade400
                          : theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (LosslessModuleService.instance.endpointUrl.isNotEmpty)
          TextButton(
            onPressed: () async {
              await context
                  .read<DwaniSettingsProvider>()
                  .clearLosslessModuleConfig();
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Clear'),
          ),
        TextButton(
          onPressed: _testing ? null : _testConnection,
          child: Text(_testing ? 'Testing...' : 'Test'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
