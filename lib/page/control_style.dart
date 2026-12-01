import 'package:flutter/material.dart';

bool _dark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;
Color controlSurface(BuildContext context) =>
    _dark(context) ? const Color(0xff353b43) : const Color(0xffedf3f7);
Color controlSelectedSurface(BuildContext context) =>
    _dark(context) ? const Color(0xff59636f) : const Color(0xffb9d1e2);
Color controlBorder(BuildContext context) =>
    _dark(context) ? const Color(0xff6b7480) : const Color(0xff8a9eae);
Color controlForeground(BuildContext context) =>
    _dark(context) ? const Color(0xffedf0f3) : const Color(0xff203749);
Color controlMutedForeground(BuildContext context) =>
    _dark(context) ? const Color(0xffaab2bc) : const Color(0xff607687);
