## Alpine 一键三件套（Xray + allwebproxy + frps）

```sh
wget -O oneclick-all.sh https://raw.githubusercontent.com/Weoworks/privacy/refs/heads/main/oneclick-all.sh && sh oneclick-all.sh
```

一条命令装三样，前两样全自动，frp 只问你一个端口：

| 组件 | 装法 | 交互 |
| --- | --- | --- |
| Xray | 调用本仓库的 `xray-alpine-oneclick.sh auto`，装内核 + 三个默认 REALITY 节点（Trojan / XHTTP / Vision） | 无 |
| allwebproxy | 从 [Releases](https://github.com/Weoworks/AllWeb-proxy/releases) 拉最新二进制，装成 OpenRC 服务，默认 18080 | 无 |
| frps | 从 [Releases](https://github.com/fatedier/frp/releases) 拉最新 frp，装成 OpenRC 服务 | 询问监听端口（默认 7000） |

重复运行是安全的：组件原地升级，Xray 节点清单、AWP state 目录、frps token 都保留。

想完全无交互：

```sh
FRP_PORT=7000 sh oneclick-all.sh
```

常用参数：

| 参数 | 说明 |
| --- | --- |
| `--frp-port N` | frps bind_port（同环境变量 `FRP_PORT`） |
| `--awp-port N` | allwebproxy 监听端口（同环境变量 `AWP_PORT`，默认 18080） |
| `--no-xray` / `--no-awp` / `--no-frp` | 跳过对应组件 |
| `--help` | 用法 |

环境变量：`AWP_PUBLIC_BASE`（对外地址，默认探测公网 IP）、`AWP_TLS=auto`（自签证书开 HTTPS）、`AWP_REPO` / `FRP_REPO` / `XRAY_SCRIPT_URL`（换下载源）。

装完会打印：Xray 管理入口、allwebproxy 地址与 API key、frps 端口与 token（附 frpc.toml 示例）。

只支持 Alpine / OpenRC（xray 脚本本身依赖 apk 与 rc-service），用 root 运行。

---

## Xray Alpine 自用
### Powered by ChatGPT & Gemini
```sh
wget https://raw.githubusercontent.com/Weoworks/privacy/refs/heads/main/xray_all.sh && bash xray_all.sh
```
or
```sh
curl -L -s https://raw.githubusercontent.com/Weoworks/privacy/refs/heads/main/xray_all.sh | bash
```
- 感谢： miku111/XrayOnAlpine(https://github.com/miku111/XrayOnAlpine)
