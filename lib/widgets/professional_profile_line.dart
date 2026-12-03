import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:twake_chat/modules/brancardage/brancardage_api.dart';
import 'package:twake_chat/widgets/matrix.dart';

class ProfessionalProfileLine extends StatefulWidget {
  const ProfessionalProfileLine({required this.userId, super.key});

  final String? userId;

  @override
  State<ProfessionalProfileLine> createState() =>
      _ProfessionalProfileLineState();
}

class _ProfessionalProfileLineState extends State<ProfessionalProfileLine> {
  late Future<String?> _line = _load();

  @override
  void didUpdateWidget(ProfessionalProfileLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) _line = _load();
  }

  Future<String?> _load() async {
    final id = widget.userId;
    final token = context.read<MatrixState?>()?.client.accessToken;
    if (id == null || token == null) return null;
    final api = BrancardageApi(token);
    try {
      final profile = await api.call(
        'professional-profiles/${Uri.encodeComponent(id)}',
      );
      final parts = [
        profile['job_title'],
        profile['service_name'],
      ].whereType<String>().where((part) => part.isNotEmpty);
      return parts.isEmpty ? null : parts.join(' · ');
    } on Exception {
      return null;
    } finally {
      api.close();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _line,
    builder: (context, snapshot) {
      final label = snapshot.data;
      if (label == null) return const SizedBox.shrink();
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    },
  );
}
