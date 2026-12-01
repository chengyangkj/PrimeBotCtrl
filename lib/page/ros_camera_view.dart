import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';
import 'image_topic_dialog.dart';

class RosCameraView extends StatefulWidget {
  const RosCameraView({
    super.key,
    required this.channel,
    required this.width,
    required this.height,
  });
  final RosChannel channel;
  final double width;
  final double height;
  @override
  State<RosCameraView> createState() => _RosCameraViewState();
}

class _RosCameraViewState extends State<RosCameraView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.channel.setCameraEnabled(true));
    });
  }

  @override
  void dispose() {
    unawaited(widget.channel.setCameraEnabled(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          children: [
            Positioned.fill(
              child: ValueListenableBuilder<CameraState>(
                valueListenable: widget.channel.cameraState,
                builder:
                    (context, state, _) => ValueListenableBuilder<Uint8List>(
                      valueListenable: widget.channel.imageData,
                      builder: (context, bytes, _) {
                        if (bytes.isNotEmpty &&
                            state == CameraState.streaming) {
                          return Image.memory(
                            bytes,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                            errorBuilder:
                                (_, __, ___) => Center(
                                  child: Text(
                                    strings.image_decode_failed,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                          );
                        }
                        final message = switch (state) {
                          CameraState.disconnected =>
                            strings.image_disconnected,
                          CameraState.unsupported => strings.image_unsupported,
                          CameraState.error => strings.image_receive_failed,
                          _ => strings.image_waiting,
                        };
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              message,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: IconButton(
                key: const ValueKey('camera-topic-settings'),
                tooltip: strings.image_topic,
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.tune, color: Colors.white, size: 18),
                onPressed:
                    () =>
                        showImageTopicDialog(context, channel: widget.channel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
