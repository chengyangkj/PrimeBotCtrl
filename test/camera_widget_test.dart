import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';
import 'package:ros_flutter_gui_app/page/image_topic_dialog.dart';
import 'package:ros_flutter_gui_app/page/ros_camera_view.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';

class CameraChannel extends RosChannel {
  CameraChannel({this.failList = false}) : super(autoConnect: false);
  final bool failList;
  final List<bool> cameraVisibility = [];
  @override
  Future<List<String>> listCompressedImageTopics() async {
    if (failList) throw StateError('Disconnected');
    return ['/camera/front/compressed', '/camera/rear/compressed'];
  }

  @override
  Future<void> setCameraEnabled(bool enabled) async {
    cameraVisibility.add(enabled);
    cameraState.value =
        enabled ? CameraState.waiting : CameraState.disconnected;
    if (!enabled) imageData.value = Uint8List(0);
  }
}

Widget localized(Widget home) => MaterialApp(
  locale: const Locale('zh'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Primebot',
      packageName: 'primebot',
      version: 'test',
      buildNumber: '1',
      buildSignature: '',
    );
    await globalSetting.init();
  });

  testWidgets(
    'topic picker lists options, saves selection and keeps it after restart',
    (tester) async {
      final channel = CameraChannel();
      await tester.pumpWidget(
        localized(
          Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed:
                        () => showImageTopicDialog(context, channel: channel),
                    child: const Text('选择话题'),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('选择话题'));
      await tester.pumpAndSettle();
      expect(find.text('/camera/front/compressed'), findsOneWidget);
      await tester.tap(find.text('/camera/rear/compressed'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(globalSetting.compressedImageTopic, '/camera/rear/compressed');
      expect(channel.imageTopic.value, '/camera/rear/compressed');
      await tester.runAsync(() => globalSetting.init());
      expect(globalSetting.compressedImageTopic, '/camera/rear/compressed');
      await tester.tap(find.text('选择话题'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('image-topic-input')),
            )
            .controller!
            .text,
        '/camera/rear/compressed',
      );
      await tester.tap(find.text('/camera/front/compressed'));
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(globalSetting.compressedImageTopic, '/camera/rear/compressed');
      expect(tester.takeException(), isNull);
      channel.dispose();
    },
  );

  testWidgets('manual image topic works offline and rejects invalid names', (
    tester,
  ) async {
    final channel = CameraChannel(failList: true);
    await tester.pumpWidget(
      localized(
        Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () => showImageTopicDialog(context, channel: channel),
                  child: const Text('选择话题'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('选择话题'));
    await tester.pumpAndSettle();
    expect(find.textContaining('暂时无法获取列表'), findsOneWidget);
    final input = find.byKey(const ValueKey('image-topic-input'));
    await tester.enterText(input, '/bad topic');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请输入有效的话题名称'), findsOneWidget);
    expect(globalSetting.compressedImageTopic, '/camera/image_raw/compressed');
    await tester.enterText(input, ' /custom/camera/compressed ');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(globalSetting.compressedImageTopic, '/custom/camera/compressed');
    expect(find.byType(AlertDialog), findsNothing);
    channel.dispose();
  });

  testWidgets(
    'camera renders compressed PNG, exposes topic picker and stops when hidden',
    (tester) async {
      final channel = CameraChannel();
      await tester.pumpWidget(
        localized(
          Scaffold(
            body: RosCameraView(channel: channel, width: 320, height: 240),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(channel.cameraVisibility, [true]);
      expect(find.text('等待压缩图像…'), findsOneWidget);
      channel.imageData.value =
          File('test/fixtures/camera.png').readAsBytesSync();
      channel.cameraState.value = CameraState.streaming;
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
      await tester.tap(find.byKey(const ValueKey('camera-topic-settings')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      expect(channel.cameraVisibility, [true, false]);
      expect(channel.imageData.value, isEmpty);
      expect(tester.takeException(), isNull);
      channel.dispose();
    },
  );
}
