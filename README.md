## Alpine 一键装（Xray + allwebproxy + frps）

```sh
wget -O oneclick-all.sh https://raw.githubusercontent.com/Weoworks/privacy/refs/heads/main/oneclick-all.sh && sh oneclick-all.sh
```

直接运行会列菜单，挑要装什么：

```
  1) 全装：Xray + allwebproxy + frps
  2) 整合装：Xray + allwebproxy（不装 frp）
  3) 只装 Xray（默认 1 个 Trojan 节点）
  4) 只装 allwebproxy
  5) 只装 frps（会问监听端口）
  6) 管理 Xray（节点 / 链接 / mihomo / 状态）
  0) 退出
```

| 组件 | 装法 |
| --- | --- |
| Xray | 复用本仓库 `xray-alpine-oneclick.sh` 的函数库，只建 1 个 Trojan 节点（`XRAY_TYPE` 可换 xhttp / vision），装完直接打印节点清单、分享链接和 mihomo 片段 |
| allwebproxy | 从 [Releases](https://github.com/Weoworks/AllWeb-proxy/releases) 拉最新二进制，装成 OpenRC 服务，默认 18080 |
| frps | 从 [Releases](https://github.com/fatedier/frp/releases) 拉最新 frp，装成 OpenRC 服务，端口问你（默认 7000） |

### 非交互

```sh
sh oneclick-all.sh --all                  # 三件套
sh oneclick-all.sh --xray-awp             # Xray + allwebproxy
sh oneclick-all.sh --xray                 # 只装 Xray
sh oneclick-all.sh --awp                  # 只装 allwebproxy
sh oneclick-all.sh --frp                  # 只装 frps
sh oneclick-all.sh --manage               # 进 Xray 管理菜单
FRP_PORT=7000 sh oneclick-all.sh --all    # frp 端口不再询问
```

### Xray 管理

`--manage`（或菜单 6）进去以后有：节点清单 / 全部分享链接 / mihomo 片段 / 新建节点 / 改端口改 SNI 删除启停 / 状态与重启 / 更新内核 / 设置节点地址与名前缀 / 原版完整菜单。

节点清单、链接、mihomo 都调用 `xray-alpine-oneclick.sh` 自己的函数生成，格式和原脚本完全一致；原版菜单随时可以 `sh /usr/local/share/oneclick/xray-alpine-oneclick.sh` 打开。

参数：`--xray-type trojan|xhttp|vision`、`--frp-port N`、`--awp-port N`、`--help`。

环境变量：`FRP_PORT`、`AWP_PORT`、`AWP_PUBLIC_BASE`、`AWP_TLS=auto`、`XRAY_TYPE`、`AWP_REPO` / `FRP_REPO` / `XRAY_SCRIPT_URL`。

重复运行是安全的：组件原地升级，Xray 节点清单、AWP state 目录、frps token 都保留。只支持 Alpine / OpenRC，用 root 运行。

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
