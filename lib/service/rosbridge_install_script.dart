import 'ssh_config.dart';

String shellQuote(String value) => "'${value.replaceAll("'", "'\"'\"'")}'";

/// Exit 10 means every IPv4/IPv6 listener belongs to an existing ROS bridge.
const rosbridgePortProbe = r'''
import os, sys

def check_port(port, proc_root='/proc'):
    inodes = set()
    readable = False
    for name in ('tcp', 'tcp6'):
        try:
            with open(os.path.join(proc_root, 'net', name)) as table:
                rows = table.readlines()[1:]
            readable = True
            for row in rows:
                cols = row.split()
                if len(cols) >= 10 and cols[3] == '0A' and int(cols[1].split(':')[1], 16) == port:
                    inodes.add(cols[9])
        except FileNotFoundError:
            continue
        except (OSError, ValueError, IndexError) as error:
            print('ERROR: 无法检查端口 %d：%s' % (port, error), file=sys.stderr)
            return 30
    if not readable:
        print('ERROR: 无法读取机器人 TCP 端口信息，安装已停止。', file=sys.stderr)
        return 30
    if not inodes:
        print('端口 %d 空闲，可以继续。' % port)
        return 0
    owners = {inode: [] for inode in inodes}
    try:
        processes = os.listdir(proc_root)
    except OSError:
        return 30
    for pid in processes:
        if not pid.isdigit():
            continue
        path = os.path.join(proc_root, pid)
        try:
            sockets = set()
            for fd in os.listdir(os.path.join(path, 'fd')):
                try:
                    link = os.readlink(os.path.join(path, 'fd', fd))
                    if link.startswith('socket:[') and link.endswith(']'):
                        sockets.add(link[8:-1])
                except OSError:
                    pass
            sockets &= inodes
            if not sockets:
                continue
            with open(os.path.join(path, 'cmdline'), 'rb') as stream:
                args = [arg.decode('utf-8', 'replace') for arg in stream.read().split(b'\0') if arg]
            executable = os.path.basename(args[0]) if args else 'unknown'
            bridge = executable in ('rosbridge_websocket', 'rosbridge_websocket.py')
            if executable.startswith('python') and '-c' not in args[1:]:
                entrypoint = next((arg for arg in args[1:] if not arg.startswith('-')), '')
                bridge = os.path.basename(entrypoint) in ('rosbridge_websocket', 'rosbridge_websocket.py')
                bridge = bridge or any(args[index:index + 2] == ['-m', 'rosbridge_server.rosbridge_websocket'] for index in range(1, len(args) - 1))
            for inode in sockets:
                owners[inode].append((pid, executable, bridge))
        except OSError:
            continue
    for processes in owners.values():
        for pid, executable, bridge in processes:
            if not bridge:
                print('ERROR: 端口 %d 被其他程序占用（PID %s，%s），安装已停止。请关闭占用程序或修改端口后重试。' % (port, pid, executable), file=sys.stderr)
                return 20
    if any(not processes for processes in owners.values()):
        print('ERROR: 端口 %d 已被占用，但无法确认占用程序，安装已停止。' % port, file=sys.stderr)
        return 30
    print('端口 %d 已由 ROS bridge 占用，复用现有服务，跳过重复安装和启动。' % port)
    return 10

if __name__ == '__main__':
    sys.exit(check_port(int(sys.argv[1]), sys.argv[2] if len(sys.argv) > 2 else '/proc'))
''';

/// Succeeds only when the managed service or its children own the port.
const rosbridgeServicePortProbe = r'''
import os, sys
port, main_pid = int(sys.argv[1]), int(sys.argv[2])
if main_pid <= 0: sys.exit(1)
pids = {main_pid}
for _ in range(10):
    before = len(pids)
    for name in os.listdir('/proc'):
        if not name.isdigit(): continue
        try:
            stat = open('/proc/' + name + '/stat').read().rsplit(')', 1)[1].split()
            if int(stat[1]) in pids: pids.add(int(name))
        except (OSError, ValueError, IndexError): pass
    if len(pids) == before: break
inodes = set()
for pid in pids:
    try:
        for fd in os.listdir('/proc/%d/fd' % pid):
            try:
                link = os.readlink('/proc/%d/fd/%s' % (pid, fd))
                if link.startswith('socket:['): inodes.add(link[8:-1])
            except OSError: pass
    except OSError: pass
for table in ('/proc/net/tcp', '/proc/net/tcp6'):
    try:
        for line in open(table).readlines()[1:]:
            cols = line.split()
            if int(cols[1].split(':')[1], 16) == port and cols[3] == '0A' and cols[9] in inodes:
                sys.exit(0)
    except OSError: pass
sys.exit(1)
''';

/// Runs as root via sudo. Credentials are supplied through SSH stdin, never
/// interpolated into this script or the process command line.
String buildRosbridgeInstallScript(RobotSshConfig config, int bridgePort) {
  if (!config.isValid ||
      bridgePort < 1 ||
      bridgePort > 65535 ||
      (config.rosDistro.isNotEmpty &&
          !RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(config.rosDistro)) ||
      (config.workspaceSetup.isNotEmpty &&
          (!config.workspaceSetup.startsWith('/') ||
              config.workspaceSetup.contains('\n')))) {
    throw ArgumentError('Invalid SSH / ROS configuration');
  }
  return '''
set -eo pipefail
requested_distro=${shellQuote(config.rosDistro)}
workspace_setup=${shellQuote(config.workspaceSetup)}
bridge_port=$bridgePort
domain_id=${config.domainId}
'''
      r'''
fail() { echo "ERROR: $*" >&2; exit 1; }
echo "正在检查机器人端口 $bridge_port..."
command -v python3 >/dev/null || fail '需要 Python 3 检查端口，安装已停止。'
if python3 - "$bridge_port" <<'PORT_CHECK'
'''
      '$rosbridgePortProbe\n'
      r'''
PORT_CHECK
then
  port_status=0
else
  port_status=$?
fi
case "$port_status" in
  0) ;;
  10)
    # A running managed bridge still needs updated workspace/domain settings.
    # Leave independently launched bridges alone; never create a second service.
    managed_port=false
    if command -v systemctl >/dev/null &&
       systemctl is-active --quiet primebot-rosbridge.service; then
      existing_start="$(systemctl show -p ExecStart --value primebot-rosbridge.service)"
      case "$existing_start" in
        */var/lib/primebot-rosbridge/start.sh*)
          service_pid="$(systemctl show -p MainPID --value primebot-rosbridge.service)"
          if python3 - "$bridge_port" "$service_pid" <<'MANAGED_PORT'
'''
      '$rosbridgeServicePortProbe\n'
      r'''
MANAGED_PORT
          then managed_port=true; fi
          ;;
      esac
    fi
    if [ "$managed_port" != true ]; then
      echo "ROSBRIDGE_READY reused=true port=$bridge_port"
      exit 0
    fi
    echo '现有 ROS bridge 属于本应用，检查并更新接口环境配置。'
    ;;
  *) fail '端口检查未通过，没有修改软件包或服务。' ;;
esac
command -v apt-get >/dev/null || fail 'Requires Ubuntu/Debian with ROS 2 apt repositories configured.'
command -v systemctl >/dev/null || fail 'Requires systemd to manage rosbridge.'
[ -d /run/systemd/system ] || fail 'systemd is not running on this robot.'
robot_user="${SUDO_USER:-root}"
robot_home="$(getent passwd "$robot_user" | cut -d: -f6)"
[ -n "$robot_home" ] || fail 'Cannot determine robot user home.'
if [ -n "$requested_distro" ]; then
  distro="$requested_distro"
else
  candidates=()
  for setup in /opt/ros/*/setup.bash; do
    [ -f "$setup" ] || continue
    root="${setup%/setup.bash}"
    [ -f "$root/bin/ros2" ] && candidates+=("${root##*/}")
  done
  [ "${#candidates[@]}" -gt 0 ] || fail 'ROS 2 not found in /opt/ros. Install ROS 2 first.'
  [ "${#candidates[@]}" -eq 1 ] || fail 'Multiple ROS 2 versions found. Select a ROS distribution in SSH settings.'
  distro="${candidates[0]}"
fi
ros_setup="/opt/ros/$distro/setup.bash"
[ -f "$ros_setup" ] && [ -f "/opt/ros/$distro/bin/ros2" ] || fail "ROS 2 $distro is not installed."
[ -z "$workspace_setup" ] || [ -f "$workspace_setup" ] || fail 'Workspace setup file does not exist.'
service_exists=false
if systemctl cat primebot-rosbridge.service >/dev/null 2>&1; then
  service_exists=true
  existing_start="$(systemctl show -p ExecStart --value primebot-rosbridge.service)"
  case "$existing_start" in
    */var/lib/primebot-rosbridge/start.sh*) ;;
    *) fail '同名服务已存在且配置不同，请先检查 primebot-rosbridge.service；不会覆盖或创建重复服务。' ;;
  esac
  echo 'ROS bridge 服务已存在，复用现有服务。'
fi
package="ros-$distro-rosbridge-suite"
if [ "$(dpkg-query -W -f='${Status}' "$package" 2>/dev/null)" = 'install ok installed' ]; then
  echo 'ROS bridge 软件包已安装，跳过重复安装。'
else
  echo "Installing rosbridge_suite for ROS 2 $distro..."
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y "$package" python3
fi
install -d -m 755 /var/lib/primebot-rosbridge
# Build a root-owned launcher. Shell quoting preserves spaces in setup paths.
{
  echo '#!/usr/bin/env bash'
  # User bashrc files commonly return early in non-interactive shells.
  # Re-enter without automatic startup files, then source bashrc exactly once.
  cat <<'USER_ENV'
if [ -r "$HOME/.bashrc" ]; then
  case $- in
    *i*) source "$HOME/.bashrc" ;;
    *) exec /bin/bash --norc -i "$0" "$@" ;;
  esac
fi
USER_ENV
  echo 'set -e'
  printf 'source %q\n' "$ros_setup"
  if [ -n "$workspace_setup" ]; then printf 'source %q\n' "$workspace_setup"; fi
  printf 'export ROS_DOMAIN_ID=%q\n' "$domain_id"
  printf 'exec ros2 launch rosbridge_server rosbridge_websocket_launch.xml port:=%q address:=0.0.0.0 max_message_size:=50000000\n' "$bridge_port"
} > /var/lib/primebot-rosbridge/start.sh.pending
launcher_changed=true
if cmp -s /var/lib/primebot-rosbridge/start.sh.pending /var/lib/primebot-rosbridge/start.sh; then
  launcher_changed=false
  rm /var/lib/primebot-rosbridge/start.sh.pending
else
  if [ -f /var/lib/primebot-rosbridge/start.sh ]; then
    cp -p /var/lib/primebot-rosbridge/start.sh /var/lib/primebot-rosbridge/start.sh.previous
  fi
  chmod 755 /var/lib/primebot-rosbridge/start.sh.pending
  mv /var/lib/primebot-rosbridge/start.sh.pending /var/lib/primebot-rosbridge/start.sh
fi
if [ "$service_exists" = false ]; then
  cat > /etc/systemd/system/primebot-rosbridge.service <<UNIT
[Unit]
Description=Primebot ROS 2 WebSocket Bridge
Wants=network-online.target
After=network-online.target
[Service]
Type=simple
User=$robot_user
WorkingDirectory=$robot_home
Environment=HOME=$robot_home
ExecStart=/bin/bash /var/lib/primebot-rosbridge/start.sh
Restart=on-failure
RestartSec=3
KillMode=control-group
[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  echo '已创建 ROS bridge 服务。'
fi
systemctl enable primebot-rosbridge.service
if [ "$port_status" = 10 ] && [ "$launcher_changed" = false ]; then
  echo "ROSBRIDGE_READY reused=true port=$bridge_port distro=$distro domain=$domain_id"
  exit 0
fi
systemctl restart primebot-rosbridge.service
echo 'Waiting for rosbridge to listen...'
# Check that THIS service owns the listening port, not an unrelated process.
ready=false
for attempt in $(seq 1 30); do
  if systemctl is-active --quiet primebot-rosbridge.service; then
    service_pid="$(systemctl show -p MainPID --value primebot-rosbridge.service)"
    if python3 - "$bridge_port" "$service_pid" <<'PY'
'''
      '$rosbridgeServicePortProbe\n'
      r'''
PY
    then ready=true; break; fi
  fi
  sleep 1
done
if [ "$ready" != true ]; then
  journalctl -u primebot-rosbridge.service -n 40 --no-pager
  fail 'rosbridge did not start or the port is occupied. See service logs above.'
fi
echo "ROSBRIDGE_READY port=$bridge_port distro=$distro domain=$domain_id"
''';
}
