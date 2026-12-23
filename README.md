# 国内中转（Realm 转发）

手机 → 国内中转 → Azure 节点 10010。运营商看到的是国内连接，不容易掐；游戏 UDP 封装在 TCP 里走。

## 一键安装

在国内机器 root 下执行，脚本会用中文一步步问你落地机 IP、落地机端口、中转机监听端口，照着填就行：

```bash
bash <(wget -qO- https://raw.githubusercontent.com/yvusaus/K/main/install-zhongzhuan.sh)
```

装完客户端只改服务器地址为国内机器 IP，端口 10010，UUID、公钥、短 ID 都不变。

提醒：云厂商安全组放行 TCP 10010。Karing 不支持 VLESS xudp，游戏/电话用 NekoBox。

## 日常管理

看中转状态（服务、监听端口、转发配置）：
```bash
zhongzhuan status
```

看当前转发规则：
```bash
zhongzhuan list
```

增加一台落地机转发（一台中转可转多台落地机，中文一步步问落地机 IP、端口、监听端口）：
```bash
zhongzhuan add
```

删除一条转发规则（按编号删）：
```bash
zhongzhuan del
```

测试到落地机通不通：
```bash
zhongzhuan check
```

启动中转：
```bash
zhongzhuan start
```

停止中转：
```bash
zhongzhuan stop
```

重启中转服务：
```bash
zhongzhuan restart
```

看中转日志（Ctrl+C 退出）：
```bash
zhongzhuan log
```

更新 Realm 到最新版（配置不变）：
```bash
zhongzhuan update
```

卸载中转（只删中转，BBR 和 TCP 调优保留）：
```bash
zhongzhuan uninstall
```
