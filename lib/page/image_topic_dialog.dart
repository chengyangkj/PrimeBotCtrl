import 'package:flutter/material.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';

Future<String?> showImageTopicDialog(
  BuildContext context, {
  RosChannel? channel,
}) => showDialog<String>(
  context: context,
  builder: (_) => _ImageTopicDialog(channel: channel),
);

class _ImageTopicDialog extends StatefulWidget {
  const _ImageTopicDialog({this.channel});
  final RosChannel? channel;
  @override
  State<_ImageTopicDialog> createState() => _ImageTopicDialogState();
}

class _ImageTopicDialogState extends State<_ImageTopicDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _topic;
  List<String> _topics = [];
  bool _loading = false;
  bool _saving = false;
  bool _loadFailed = false;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    _topic = TextEditingController(text: globalSetting.compressedImageTopic);
    _refresh();
  }

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (widget.channel == null) {
      setState(() => _loadFailed = true);
      return;
    }
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final topics = await widget.channel!.listCompressedImageTopics();
      if (mounted)
        setState(() {
          _topics = topics;
          _loading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loadFailed = true;
          _loading = false;
        });
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    final topic = _topic.text.trim();
    try {
      if (widget.channel != null) {
        await widget.channel!.setImageTopic(topic);
      } else {
        await globalSetting.setCompressedImageTopic(topic);
      }
      if (mounted) Navigator.pop(context, topic);
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(strings.image_topic),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(strings.image_topic_hint),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const ValueKey('image-topic-input'),
                    controller: _topic,
                    enabled: !_saving,
                    onChanged: (_) => setState(() {}),
                    autocorrect: false,
                    decoration: const InputDecoration(
                      hintText: '/camera/image_raw/compressed',
                    ),
                    validator:
                        (value) =>
                            RegExp(
                                  r'^/?[a-zA-Z_][a-zA-Z0-9_]*(/[a-zA-Z_][a-zA-Z0-9_]*)*$',
                                ).hasMatch(value?.trim() ?? '')
                                ? null
                                : strings.image_topic_invalid,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(child: Text(strings.image_available_topics)),
                      IconButton(
                        key: const ValueKey('refresh-image-topics'),
                        tooltip: strings.image_refresh_topics,
                        onPressed: _loading || _saving ? null : _refresh,
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  if (_loading) const LinearProgressIndicator(),
                  if (_loadFailed) Text(strings.image_topics_unavailable),
                  if (!_loading && !_loadFailed && _topics.isEmpty)
                    Text(strings.image_no_topics),
                  for (final topic in _topics)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(topic),
                      trailing:
                          _topic.text.trim() == topic
                              ? const Icon(Icons.check, size: 18)
                              : null,
                      onTap:
                          _saving
                              ? null
                              : () => setState(() => _topic.text = topic),
                    ),
                  if (_saveFailed)
                    Text(
                      strings.image_topic_save_failed,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(strings.ssh_save),
          ),
        ],
      ),
    );
  }
}
