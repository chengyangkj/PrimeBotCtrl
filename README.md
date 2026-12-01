# primeBotCtrl

使用 Flutter 和 ROS bridge 的机器人控制 App，默认中文。

主屏幕显示 Q1 或 T1 的真实 URDF 模型，按实时关节名称与弧度值更新姿态。支持拖动旋转、双指缩放，机型自动识别，也可手动选择。地图显示、导航、重定位、激光和二维 TF 解析已删除。

左侧移动摇杆与右侧转向摇杆直接以 20 Hz 发布 `app_proxy` 归一化遥控量，不自动切换模式。常用动作围绕右侧摇杆排列，点击小「＋」可查看全部；模仿类动作隐藏。动作按钮在 3 秒内再次点击同一动作后才执行。红色阻尼按钮需要按住 1 秒，背景从左向右填满后执行，提前松手取消。

顶部显示实际 BMS 电量、电压、电流与实际速度；相机通过 ROS bridge 订阅压缩图像。连接失败时支持 SSH 自动安装 ROS bridge，密码或私钥配置全局复用，安装日志在前台弹窗显示。

## 运行

```sh
flutter pub get
flutter run
```

模型资源和同步接口见 [3D 显示说明](doc/robot_3d.md)，动作接口见 [动作说明](doc/mc_actions.md)。

## 来源与许可

PrimeBotCtrl 基于 [ROS Flutter GUI App](https://github.com/chengyangkj/ROS_Flutter_Gui_App) 改造，感谢[原项目贡献者](https://github.com/chengyangkj/ROS_Flutter_Gui_App/graphs/contributors)，包括 [ncnynl](https://github.com/ncnynl)。项目沿用 [CC BY-NC-SA 4.0 许可证](LICENSE)。
