#!/usr/bin/env bash
# 国内中转一键安装：Realm TCP 转发到落地机节点
# 用法（Debian/Ubuntu，root）：bash install-zhongzhuan.sh 落地机IP 落地端口 [本地监听端口]
# 例：bash install-zhongzhuan.sh 1.2.3.4 10010
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "请用 root 运行" >&2; exit 1; }
REMOTE_IP="${1:-}"; REMOTE_PORT="${2:-}"; LISTEN_PORT="${3:-}"
if [ -z "$REMOTE_IP" ]; then
  echo "========================================"
  echo "        国内中转一键安装（Realm）"
  echo "========================================"
  read -r -p "请输入落地机 IP（Azure 节点 IP）: " REMOTE_IP
  read -r -p "请输入落地机端口（默认 10010，直接回车）: " REMOTE_PORT
  read -r -p "请输入中转机监听端口（默认 10010，直接回车）: " LISTEN_PORT
  REMOTE_PORT="${REMOTE_PORT:-10010}"; LISTEN_PORT="${LISTEN_PORT:-10010}"
  echo "----------------------------------------"
  echo "落地机: $REMOTE_IP:$REMOTE_PORT"
  echo "中转监听端口: $LISTEN_PORT"
  read -r -p "确认安装？输入 y 继续: " OK
  [ "$OK" = "y" ] || [ "$OK" = "Y" ] || { echo "已取消"; exit 0; }
fi
REMOTE_PORT="${REMOTE_PORT:-10010}"; LISTEN_PORT="${LISTEN_PORT:-10010}"
[ -n "$REMOTE_IP" ] || { echo "落地机 IP 不能为空" >&2; exit 1; }
export DEBIAN_FRONTEND=noninteractive
echo "=== 1. 基础组件 ==="
apt-get update -qq && apt-get install -y -qq curl wget ca-certificates iproute2 >/dev/null && echo APT_OK
echo "=== 2. BBR + TCP 调优 ==="
printf "net.core.default_qdisc=fq\nnet.ipv4.tcp_congestion_control=bbr\n" > /etc/sysctl.d/99-bbr.conf
printf "net.core.rmem_max=16777216\nnet.core.wmem_max=16777216\nnet.ipv4.tcp_rmem=4096 87380 16777216\nnet.ipv4.tcp_wmem=4096 65536 16777216\nnet.ipv4.tcp_slow_start_after_idle=0\n" > /etc/sysctl.d/99-tcp-tune.conf
modprobe tcp_bbr 2>/dev/null || true; sysctl --system >/dev/null 2>&1 || true
echo "拥塞控制: $(cat /proc/sys/net/ipv4/tcp_congestion_control)"
echo "=== 3. 安装 Realm（官方版） ==="
ARCH=$(uname -m); case "$ARCH" in x86_64) A=x86_64-unknown-linux-gnu;; aarch64) A=aarch64-unknown-linux-gnu;; *) echo "不支持的架构 $ARCH" >&2; exit 1;; esac
VER=$(curl -fsSL https://api.github.com/repos/zhboner/realm/releases/latest | grep -o '"tag_name": *"[^"]*"' | head -1 | cut -d'"' -f4)
curl -fsSL "https://github.com/zhboner/realm/releases/download/$VER/realm-$A.tar.gz" -o /tmp/realm.tar.gz
tar -xzf /tmp/realm.tar.gz -C /tmp && install -m 755 /tmp/realm /usr/local/bin/realm && rm -f /tmp/realm.tar.gz /tmp/realm
realm --version || true
echo "=== 4. 转发配置 $LISTEN_PORT -> $REMOTE_IP:$REMOTE_PORT (TCP) ==="
mkdir -p /etc/realm
cat > /etc/realm/config.toml <<EOF
[network]
no_tcp = false
use_udp = false
[[endpoints]]
listen = "0.0.0.0:$LISTEN_PORT"
remote = "$REMOTE_IP:$REMOTE_PORT"
EOF
cat > /etc/systemd/system/realm.service <<'UNIT'
[Unit]
Description=Realm TCP Relay
After=network-online.target
Wants=network-online.target
[Service]
ExecStart=/usr/local/bin/realm -c /etc/realm/config.toml
Restart=always
RestartSec=3
LimitNOFILE=1048576
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload; systemctl enable realm >/dev/null 2>&1 || true; systemctl restart realm
echo "=== 5. zhongzhuan 管理命令 ==="
cat > /usr/local/bin/zhongzhuan <<'EOF'
#!/bin/bash
# zhongzhuan 中转管理命令
cfg=/etc/realm/config.toml
case "$1" in
  status|"") echo "=== 服务状态 ==="; systemctl status realm --no-pager -l | head -15; echo "=== 监听端口 ==="; ss -ltnp | grep realm; echo "=== 转发配置 ==="; cat $cfg;;
  list) echo "当前转发规则："; grep -E 'listen|remote' $cfg;;
  add)
    read -r -p "请输入落地机 IP: " RIP
    read -r -p "请输入落地机端口（默认 10010，直接回车）: " RPORT; RPORT="${RPORT:-10010}"
    read -r -p "请输入中转监听端口（默认 10010，直接回车）: " LPORT; LPORT="${LPORT:-10010}"
    if grep -q "0.0.0.0:$LPORT" $cfg; then echo "监听端口 $LPORT 已被占用，换一个端口"; exit 1; fi
    cat >> $cfg <<CFG
[[endpoints]]
listen = "0.0.0.0:$LPORT"
remote = "$RIP:$RPORT"
CFG
    systemctl restart realm; sleep 1; echo "已增加转发: $LPORT -> $RIP:$RPORT，服务: $(systemctl is-active realm)";;
  del)
    echo "当前转发规则："; grep -E 'listen|remote' $cfg | paste - - | cat -n
    read -r -p "请输入要删除的规则编号: " N
    python3 - "$cfg" "$N" <<'PYEOF'
import sys,re
cfg,n=sys.argv[1],int(sys.argv[2])
t=open(cfg).read(); parts=re.split(r'(?=\[\[endpoints\]\])',t)
head,eps=parts[0],parts[1:]
if n<1 or n>len(eps): print("编号不对"); sys.exit(1)
del eps[n-1]; open(cfg,'w').write(head+''.join(eps)); print("已删除第",n,"条")
PYEOF
    systemctl restart realm; sleep 1; systemctl is-active realm;;
  check) RIP=$(grep remote $cfg | cut -d'"' -f2); echo "测试到落地机 $RIP ..."; timeout 8 bash -c "exec 3<>/dev/tcp/${RIP%:*}/${RIP#*:}" && echo "落地机端口通" || echo "落地机端口不通，检查落地机节点和安全组";;
  start) systemctl start realm; sleep 1; systemctl is-active realm;;
  stop) systemctl stop realm; echo stopped;;
  restart) systemctl restart realm; sleep 1; systemctl is-active realm;;
  log) journalctl -u realm -f --no-pager;;
  update)
    ARCH=$(uname -m); case "$ARCH" in x86_64) A=x86_64-unknown-linux-gnu;; aarch64) A=aarch64-unknown-linux-gnu;; *) echo "不支持的架构"; exit 1;; esac
    VER=$(curl -fsSL https://api.github.com/repos/zhboner/realm/releases/latest | grep -o '"tag_name": *"[^"]*"' | head -1 | cut -d'"' -f4)
    echo "更新 Realm 到 $VER ..."
    curl -fsSL "https://github.com/zhboner/realm/releases/download/$VER/realm-$A.tar.gz" -o /tmp/realm.tar.gz && tar -xzf /tmp/realm.tar.gz -C /tmp && install -m 755 /tmp/realm /usr/local/bin/realm && rm -f /tmp/realm.tar.gz /tmp/realm
    systemctl restart realm; sleep 1; realm --version; systemctl is-active realm;;
  uninstall) systemctl disable --now realm 2>/dev/null || true; rm -rf /etc/realm /etc/systemd/system/realm.service /usr/local/bin/realm /usr/local/bin/zhongzhuan; systemctl daemon-reload; echo "中转已卸载（BBR/调优保留）";;
  *) echo "用法（中文说明）:"; echo "  zhongzhuan status   看状态"; echo "  zhongzhuan list     看转发规则"; echo "  zhongzhuan add      增加一台落地机转发（中文一步步问）"; echo "  zhongzhuan del      删除一条转发规则"; echo "  zhongzhuan check    测试落地机通不通"; echo "  zhongzhuan start    启动"; echo "  zhongzhuan stop     停止"; echo "  zhongzhuan restart  重启"; echo "  zhongzhuan log      看日志"; echo "  zhongzhuan update   更新 Realm 到最新版"; echo "  zhongzhuan uninstall 卸载中转";;
esac
EOF
chmod +x /usr/local/bin/zhongzhuan
sleep 1
echo "realm: $(systemctl is-active realm)"
IP=$(curl -fsS --max-time 10 https://api.ipify.org || echo "查不到公网IP")
echo "中转装好了：客户端服务器地址改成 $IP，端口 $LISTEN_PORT，其它不变。"
echo "提醒：云厂商安全组放行 TCP $LISTEN_PORT。管理：zhongzhuan status"
echo ALL_DONE
