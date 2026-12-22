# Karing 节点模板

把下面代码框整段复制（右上角有复制按钮），改掉占位内容后，在 Karing 里从剪贴板导入。

要改的占位：`名称`（两处都要改，填同一个节点名称）、`节点IP`（server 那里填 IP）、`"端口"`（换成端口数字，不带引号）、`UUID密码`、`公钥`、`短ID`。

```yaml
mixed-port: 7890
mode: global
proxies:
  - name: "名称"
    type: vless
    server: "节点IP"
    port: "端口"
    uuid: "UUID密码"
    network: tcp
    tls: true
    udp: true
    flow: xtls-rprx-vision
    packet-encoding: xudp
    servername: azure.microsoft.com
    client-fingerprint: chrome
    reality-opts:
      public-key: "公钥"
      short-id: "短ID"
    skip-cert-verify: true
proxy-groups:
  - name: PROXY
    type: select
    proxies:
      - "名称"
rules:
  - MATCH,PROXY
```
