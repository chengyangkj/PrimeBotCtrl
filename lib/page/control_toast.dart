import 'package:flutter/material.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'control_style.dart';

/// Transient feedback, without reserving space in the game HUD.
void showControlToast(BuildContext context, String message) {
  if (!context.mounted || message.isEmpty) return;
  final toast = FToast()..init(context);
  toast.removeQueuedCustomToasts();
  toast.showToast(
    gravity: ToastGravity.BOTTOM,
    toastDuration: const Duration(seconds: 2),
    child: IgnorePointer(
      child: Material(
        color: controlSurface(context),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.75,
            ),
            child: Text(
              message,
              style: TextStyle(color: controlForeground(context), fontSize: 13),
            ),
          ),
        ),
      ),
    ),
  );
}
