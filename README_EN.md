# primeBotCtrl

A Flutter robot controller using ROS bridge, with Chinese as the default language.

The main screen renders the supplied Q1 and T1 URDF models and applies measured joint positions by name, in radians. Drag to orbit and pinch to zoom. Robot identity selects the model automatically; a manual selector is available. The former 2D map, navigation, localization, laser and map TF code has been removed.

Joysticks publish normalized `app_proxy` input at 20 Hz without changing modes. Common actions surround the right joystick, and the small “+” opens all actions. Mimic actions are hidden. Tap the same action again within three seconds to confirm. Hold the red damping button for one second; its background fills from left to right. Releasing early cancels.

Actual BMS and velocity telemetry, compressed camera topics and SSH bridge installation remain supported.

```sh
flutter pub get
flutter run
```

See [3D rendering](doc/robot_3d.md) and [motion actions](doc/mc_actions.md).

## Attribution and license

PrimeBotCtrl is adapted from [ROS Flutter GUI App](https://github.com/chengyangkj/ROS_Flutter_Gui_App). Thanks to the [upstream contributors](https://github.com/chengyangkj/ROS_Flutter_Gui_App/graphs/contributors), including [ncnynl](https://github.com/ncnynl). The project retains the [CC BY-NC-SA 4.0 license](LICENSE).
