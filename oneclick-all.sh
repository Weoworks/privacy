#!/bin/sh
# =====================================================================
#  oneclick-all.sh   v1.0
#  Alpine Linux 一键装三件套（OpenRC + BusyBox ash）
#
#    1) Xray          调用 xray-alpine-oneclick.sh auto，
#                     装内核 + 三个默认 REALITY 节点（Trojan / XHTTP / Vision）
#    2) allwebproxy   从 GitHub Releases 拉最新二进制，装成 OpenRC 服务
#    3) frps          从 GitHub Releases 拉最新 frp，装成 OpenRC 服务，
#                     端口会交互询问（默认 7000）
#
#  用法：
#    sh oneclick-all.sh                     # 前两项全自动，frp 问端口
#    FRP_PORT=7000 sh oneclick-all.sh       # 完全无交互
#    sh oneclick-all.sh --frp-port 7100
#    sh oneclick-all.sh --no-frp            # 只装前两项
#    sh oneclick-all.sh --no-xray --no-awp  # 只装 frps
#    sh oneclick-all.sh --help
#
#  环境变量：
#    FRP_PORT          frps bind_port（不填则询问；没有终端时用 7000）
#    AWP_PORT          allwebproxy 监听端口，默认 18080
#    AWP_PUBLIC_BASE   对外基础 URL，默认用探测到的公网 IP 拼
#    AWP_TLS=auto      用自签证书开 HTTPS
#    AWP_REPO / FRP_REPO / XRAY_SCRIPT_URL   换下载源（镜像、自建 fork）
#
#  重复运行是安全的：组件原地升级，Xray 节点清单、AWP state 目录、
#  frps token 全部保留，不会重置。
# =====================================================================

set -e
umask 022
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH
export PATH

# ---------- 默认值 ----------
XRAY_SCRIPT_URL_DEFAULT="https://raw.githubusercontent.com/Weoworks/privacy/refs/heads/main/xray-alpine-oneclick.sh"
AWP_REPO_DEFAULT="Weoworks/AllWeb-proxy"
FRP_REPO_DEFAULT="fatedier/frp"
AWP_PORT_DEFAULT="18080"
FRP_PORT_DEFAULT="7000"

AWP_DIR="/opt/allwebproxy"
AWP_STATE="$AWP_DIR/state"
AWP_BIN="$AWP_DIR/allwebproxy"
FRP_BIN="/usr/local/bin/frps"
FRP_ETC="/etc/frp"
FRP_CONF="$FRP_ETC/frps.toml"
FRP_TOKEN_FILE="$FRP_ETC/frps.token"
LOCAL_SCRIPT_DIR="/usr/local/share/oneclick"

DO_XRAY=1
DO_AWP=1
DO_FRP=1

# ---------- 输出 ----------
if [ -t 1 ]; then
    C_0=$(printf '\033[0m')
    C_C=$(printf '\033[36m')
    C_G=$(printf '\033[32m')
    C_Y=$(printf '\033[33m')
    C_R=$(printf '\033[31m')
else
    C_0=""
    C_C=""
    C_G=""
    C_Y=""
    C_R=""
fi

info() { printf '%s==>%s %s\n' "$C_C" "$C_0" "$*"; }
ok()   { printf '%s[ OK ]%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf '%s[WARN]%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
die()  { printf '%s[FAIL]%s %s\n' "$C_R" "$C_0" "$*" >&2; exit 1; }
section() { printf '\n%s========== %s ==========%s\n' "$C_C" "$*" "$C_0"; }

need_cmd() { command -v "$1" >/dev/null 2>&1; }

usage() {
    cat <<'USAGE'
用法: sh oneclick-all.sh [选项]

  --frp-port N     frps 的 bind_port（同 FRP_PORT 环境变量，默认交互询问）
  --awp-port N     allwebproxy 监听端口（同 AWP_PORT，默认 18080）
  --no-xray        跳过 Xray
  --no-awp         跳过 allwebproxy
  --no-frp         跳过 frps
  -h, --help       显示本帮助

示例:
  sh oneclick-all.sh                  # 全自动，只问 frp 端口
  FRP_PORT=7000 sh oneclick-all.sh    # 完全无交互
  AWP_PORT=28080 AWP_TLS=auto sh oneclick-all.sh
USAGE
}

# ---------- 参数 ----------
while [ $# -gt 0 ]; do
    case "$1" in
        --frp-port)
            [ $# -ge 2 ] || die "--frp-port 缺少参数"
            FRP_PORT=$2
            shift 2
            ;;
        --frp-port=*)
            FRP_PORT=$(printf '%s' "$1" | sed 's/^[^=]*=//')
            shift
            ;;
        --awp-port)
            [ $# -ge 2 ] || die "--awp-port 缺少参数"
            AWP_PORT=$2
            shift 2
            ;;
        --awp-port=*)
            AWP_PORT=$(printf '%s' "$1" | sed 's/^[^=]*=//')
            shift
            ;;
        --no-xray) DO_XRAY=0; shift ;;
        --no-awp)  DO_AWP=0;  shift ;;
        --no-frp)  DO_FRP=0;  shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "未知参数: $1（--help 看用法）" ;;
    esac
done

# ---------- 下载 ----------
fetch() { # $1=url $2=dest
    _furl=$1
    _fdest=$2
    rm -f "$_fdest"
    if need_cmd curl; then
        if curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 -o "$_fdest" "$_furl" 2>/dev/null; then
            if [ -s "$_fdest" ]; then
                return 0
            fi
        fi
    fi
    if need_cmd wget; then
        if wget -q -T 40 -t 3 -O "$_fdest" "$_furl" 2>/dev/null; then
            if [ -s "$_fdest" ]; then
                return 0
            fi
        fi
    fi
    rm -f "$_fdest"
    return 1
}

gh_latest_url() { # $1=owner/repo $2=asset 文件名正则 -> 打印下载地址
    _grepo=$1
    _gpat=$2
    _gjson="$TMP/api.json"
    _gurl=""
    if fetch "https://api.github.com/repos/$_grepo/releases/latest" "$_gjson"; then
        _gurl=$(tr -d '\r' < "$_gjson" | grep -o 'https://[^"]*' | grep -E "$_gpat" | head -n 1 || true)
    fi
    rm -f "$_gjson"
    printf '%s' "$_gurl"
}

gh_latest_tag() { # $1=owner/repo -> 最新 tag（如 v1.0.0），走 releases.atom
    _trepo=$1
    _tatom="$TMP/atom.xml"
    _ttag=""
    if fetch "https://github.com/$_trepo/releases.atom" "$_tatom"; then
        _ttag=$(tr -d '\r' < "$_tatom" | grep -o '/releases/tag/[^"]*' | head -n 1 | sed 's#^.*/tag/##' || true)
    fi
    rm -f "$_tatom"
    printf '%s' "$_ttag"
}

sha256_of() {
    if need_cmd sha256sum; then
        sha256sum "$1" | cut -d' ' -f1
    elif need_cmd shasum; then
        shasum -a 256 "$1" | cut -d' ' -f1
    else
        printf ''
    fi
}

verify_asset() { # $1=本地文件 $2=校验文件 url $3=压缩包文件名
    _vfile=$1
    _vsums=$2
    _vname=$3
    _vgot=$(sha256_of "$_vfile")
    if [ -z "$_vgot" ]; then
        warn "没有 sha256sum，跳过校验"
        return 0
    fi
    if ! fetch "$_vsums" "$TMP/sums.txt"; then
        warn "拿不到校验文件，跳过校验"
        return 0
    fi
    _vexp=$(tr -d '\r' < "$TMP/sums.txt" | awk -v n="$_vname" '$2==n {print $1; exit}')
    rm -f "$TMP/sums.txt"
    if [ -z "$_vexp" ]; then
        warn "校验文件里没有 $_vname，跳过校验"
        return 0
    fi
    if [ "$_vexp" = "$_vgot" ]; then
        ok "sha256 校验通过"
    else
        die "sha256 不匹配（期望 $_vexp，实际 $_vgot），已中止"
    fi
}

detect_arch() {
    _m=$(uname -m)
    case "$_m" in
        x86_64|amd64)
            AWP_ARCH=amd64
            FRP_ARCH=amd64
            ;;
        aarch64|arm64)
            AWP_ARCH=arm64
            FRP_ARCH=arm64
            ;;
        armv7l|armv7|armv6l|armhf)
            AWP_ARCH=armv7
            FRP_ARCH=arm
            ;;
        i386|i486|i586|i686)
            AWP_ARCH=386
            FRP_ARCH=386
            ;;
        *)
            die "不支持的架构: $_m"
            ;;
    esac
    info "架构 $_m -> allwebproxy/$AWP_ARCH  frp/$FRP_ARCH"
}

detect_public_ip() {
    for _svc in https://api.ipify.org https://ifconfig.me/ip https://ipinfo.io/ip; do
        _ip=""
        if need_cmd wget; then
            _ip=$(wget -q -T 8 -t 1 -O - "$_svc" 2>/dev/null | tr -d ' \r\n' || true)
        fi
        if [ -z "$_ip" ] && need_cmd curl; then
            _ip=$(curl -fsS --max-time 8 "$_svc" 2>/dev/null | tr -d ' \r\n' || true)
        fi
        case "$_ip" in
            "") continue ;;
            *[!0-9a-fA-F.:]*) continue ;;
        esac
        if [ -n "$_ip" ]; then
            printf '%s' "$_ip"
            return 0
        fi
    done
    printf ''
}

http_ok() { # $1=url $2=insecure 时忽略证书
    if need_cmd wget; then
        if [ "$2" = "insecure" ]; then
            if wget -q --no-check-certificate -T 3 -O /dev/null "$1" 2>/dev/null; then
                return 0
            fi
        else
            if wget -q -T 3 -O /dev/null "$1" 2>/dev/null; then
                return 0
            fi
        fi
    fi
    if need_cmd curl; then
        if [ "$2" = "insecure" ]; then
            if curl -fsS -k --max-time 3 -o /dev/null "$1" 2>/dev/null; then
                return 0
            fi
        else
            if curl -fsS --max-time 3 -o /dev/null "$1" 2>/dev/null; then
                return 0
            fi
        fi
    fi
    return 1
}

install_deps() {
    section "0/3 基础环境"
    [ "$(id -u)" = "0" ] || die "请用 root 运行（su - 或 sudo -i）"
    if [ ! -f /etc/alpine-release ]; then
        warn "没检测到 /etc/alpine-release：本脚本按 Alpine/OpenRC 编写"
    fi
    need_cmd rc-service || die "缺少 rc-service（OpenRC），本脚本只支持 Alpine"
    if need_cmd apk; then
        apk add --no-cache ca-certificates tzdata >/dev/null 2>&1 || warn "apk 安装 ca-certificates/tzdata 失败，HTTPS 下载可能出错"
        update-ca-certificates >/dev/null 2>&1 || true
    fi
    need_cmd wget || need_cmd curl || die "既没有 wget 也没有 curl，无法下载"
    ok "环境就绪"
}

# ---------- 1) Xray ----------
install_xray() {
    section "1/3 Xray"
    _xurl=$XRAY_SCRIPT_URL
    if [ -z "$_xurl" ]; then
        _xurl=$XRAY_SCRIPT_URL_DEFAULT
    fi
    mkdir -p "$LOCAL_SCRIPT_DIR"
    _xdst="$LOCAL_SCRIPT_DIR/xray-alpine-oneclick.sh"
    info "下载 $_xurl"
    fetch "$_xurl" "$_xdst" || die "下载 Xray 一键脚本失败（网络或代理问题）"
    chmod 0755 "$_xdst"
    info "执行 auto 模式：装内核 + 三个默认节点，全程不询问"
    if ! sh "$_xdst" auto < /dev/null; then
        die "Xray 安装失败，可单独重跑: sh $_xdst auto"
    fi
    XRAY_LOCAL_SCRIPT=$_xdst
    ok "Xray 完成，节点清单 /usr/local/etc/xray/nodes.conf"
}

# ---------- 2) allwebproxy ----------
install_awp() {
    section "2/3 allwebproxy"
    _arepo=$AWP_REPO
    if [ -z "$_arepo" ]; then
        _arepo=$AWP_REPO_DEFAULT
    fi
    _aport=$AWP_PORT
    if [ -z "$_aport" ]; then
        _aport=$AWP_PORT_DEFAULT
    fi
    _apat="allwebproxy_[^\"]*_linux_$AWP_ARCH\.tar\.gz"

    info "查询 $_arepo 最新 Release"
    _aurl=$(gh_latest_url "$_arepo" "$_apat")
    if [ -z "$_aurl" ]; then
        warn "GitHub API 不可用，改用 releases.atom 的 tag 拼地址"
        _atag=$(gh_latest_tag "$_arepo")
        if [ -n "$_atag" ]; then
            _aver0=$(printf '%s' "$_atag" | sed 's/^v//')
            _aurl="https://github.com/$_arepo/releases/download/$_atag/allwebproxy_"$_aver0"_linux_$AWP_ARCH.tar.gz"
        fi
    fi
    [ -n "$_aurl" ] || die "解析不到 allwebproxy 下载地址（GitHub API 与 releases.atom 都失败）"

    _abase=$(basename "$_aurl")
    _atgz="$TMP/awp.tar.gz"
    info "下载 $_abase"
    fetch "$_aurl" "$_atgz" || die "下载 allwebproxy 失败"
    _aver=$(printf '%s' "$_abase" | sed 's/^allwebproxy_//; s/_linux_.*$//')
    _adir=$(dirname "$_aurl")
    verify_asset "$_atgz" "$_adir/allwebproxy_"$_aver"_checksums.txt" "$_abase"

    _ax="$TMP/awp"
    rm -rf "$_ax"
    mkdir -p "$_ax"
    tar -xzf "$_atgz" -C "$_ax" || die "解压 allwebproxy 失败"
    _asrc=$(find "$_ax" -type f -name allwebproxy | head -n 1)
    [ -n "$_asrc" ] || die "压缩包里没找到 allwebproxy 二进制"
    mkdir -p "$AWP_DIR"
    cp -f "$_asrc" "$AWP_BIN"
    chmod 0755 "$AWP_BIN"
    ok "二进制 $AWP_BIN（v$_aver）"

    id awp >/dev/null 2>&1 || adduser -S -D -H -h "$AWP_DIR" -s /sbin/nologin awp
    mkdir -p "$AWP_STATE"
    chown -R awp "$AWP_STATE"

    _atls=""
    _ascheme="http"
    if [ "$AWP_TLS" = "auto" ]; then
        _atls="--tls-auto"
        _ascheme="https"
    fi
    _apb=""
    if [ -n "$AWP_PUBLIC_BASE" ]; then
        _apb="--public-base $AWP_PUBLIC_BASE"
    else
        _aip=$(detect_public_ip)
        if [ -n "$_aip" ]; then
            PUBLIC_IP=$_aip
            AWP_PUBLIC_BASE="$_ascheme://$_aip:$_aport"
            _apb="--public-base $AWP_PUBLIC_BASE"
        else
            warn "探测不到公网 IP，分享链接会用请求里的 Host"
        fi
    fi

    _amem=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || printf 0)
    _agomem=""
    if [ -n "$_amem" ]; then
        if [ "$_amem" -gt 0 ] 2>/dev/null; then
            _amb=$((_amem / 1024 * 6 / 10))
            if [ "$_amb" -lt 64 ]; then
                _amb=64
            fi
            _agomem="export GOMEMLIMIT=$_amb"'MiB'
        fi
    fi

    cat > /etc/init.d/allwebproxy <<EOF
#!/sbin/openrc-run
name="allwebproxy"
description="allwebproxy - encrypted reverse proxy"

command="$AWP_BIN"
command_args="--listen 0.0.0.0:$_aport --state-dir $AWP_STATE --log-level warn --max-sessions 500 --max-document-bytes 2097152 --max-asset-bytes 16777216 --persist-interval 60s --raw-documents=false $_apb $_atls"
command_user="awp"
command_background="yes"
pidfile="/run/allwebproxy.pid"

output_log="/var/log/allwebproxy.log"
error_log="/var/log/allwebproxy.log"

$_agomem
export GOGC=50

depend() {
    need net
}

start_pre() {
    checkpath --directory --owner awp --mode 0755 $AWP_STATE
    checkpath --file --owner awp --mode 0640 /var/log/allwebproxy.log
}
EOF
    chmod 0755 /etc/init.d/allwebproxy
    rc-update add allwebproxy default >/dev/null 2>&1 || true
    if ! rc-service allwebproxy restart >/dev/null 2>&1; then
        rc-service allwebproxy start >/dev/null 2>&1 || warn "allwebproxy 启动失败，看 /var/log/allwebproxy.log"
    fi

    if [ "$_ascheme" = "https" ]; then
        _aprobe="https://127.0.0.1:$_aport/api/health"
        _ains="insecure"
    else
        _aprobe="http://127.0.0.1:$_aport/api/health"
        _ains=""
    fi
    _ai=0
    while [ "$_ai" -lt 15 ]; do
        if http_ok "$_aprobe" "$_ains"; then
            break
        fi
        _ai=$((_ai + 1))
        sleep 1
    done
    if http_ok "$_aprobe" "$_ains"; then
        ok "健康检查通过（$_aprobe）"
    else
        warn "健康检查没通过，看 /var/log/allwebproxy.log"
    fi

    AWP_PORT_USED=$_aport
    AWP_SCHEME=$_ascheme
    AWP_PUBLIC_BASE_USED=$AWP_PUBLIC_BASE
    if [ -z "$AWP_PUBLIC_BASE_USED" ]; then
        AWP_PUBLIC_BASE_USED="$_ascheme://<本机 IP>:$_aport"
    fi
    AWP_KEY=$(cat "$AWP_STATE/api.key" 2>/dev/null || printf '')
}

# ---------- 3) frps ----------
ask_frp_port() {
    _pdef=$FRP_PORT_DEFAULT
    if [ -n "$FRP_PORT" ]; then
        printf '%s' "$FRP_PORT"
        return 0
    fi
    _ptries=0
    while [ "$_ptries" -lt 3 ]; do
        _ptries=$((_ptries + 1))
        printf '请输入 frps 监听端口 [%s]: ' "$_pdef" >&2
        _pans=""
        if [ -t 0 ]; then
            read -r _pans || _pans=""
        elif [ -c /dev/tty ]; then
            if ! { read -r _pans < /dev/tty; } 2>/dev/null; then
                warn "读不到终端输入，改用默认端口 $_pdef（可用 FRP_PORT 指定）"
                printf '%s' "$_pdef"
                return 0
            fi
        else
            warn "没有可交互的终端，直接用默认端口 $_pdef（可用 FRP_PORT 指定）"
            printf '%s' "$_pdef"
            return 0
        fi
        if [ -z "$_pans" ]; then
            _pans=$_pdef
        fi
        case "$_pans" in
            *[!0-9]*)
                warn "端口必须是数字"
                continue
                ;;
        esac
        if [ "$_pans" -lt 1 ] || [ "$_pans" -gt 65535 ]; then
            warn "端口范围 1-65535"
            continue
        fi
        printf '%s' "$_pans"
        return 0
    done
    warn "输入次数用完，改用默认 $_pdef"
    printf '%s' "$_pdef"
}

install_frp() {
    section "3/3 frps"
    _fport=$(ask_frp_port)
    info "frps 端口: $_fport"

    _frepo=$FRP_REPO
    if [ -z "$_frepo" ]; then
        _frepo=$FRP_REPO_DEFAULT
    fi
    _fpat="frp_[0-9.]*_linux_$FRP_ARCH\.tar\.gz"
    info "查询 $_frepo 最新 Release"
    _furl=$(gh_latest_url "$_frepo" "$_fpat")
    if [ -z "$_furl" ]; then
        warn "GitHub API 不可用，改用 releases.atom 的 tag 拼地址"
        _ftag=$(gh_latest_tag "$_frepo")
        if [ -n "$_ftag" ]; then
            _fver=$(printf '%s' "$_ftag" | sed 's/^v//')
            _furl="https://github.com/$_frepo/releases/download/$_ftag/frp_"$_fver"_linux_$FRP_ARCH.tar.gz"
        fi
    fi
    if [ -z "$_furl" ]; then
        warn "frp 官方没有 linux/$FRP_ARCH 的发行包，跳过 frps"
        FRP_SKIPPED=1
        return 0
    fi

    _fbase=$(basename "$_furl")
    _ftgz="$TMP/frp.tar.gz"
    info "下载 $_fbase"
    fetch "$_furl" "$_ftgz" || die "下载 frp 失败"
    _fdir=$(dirname "$_furl")
    verify_asset "$_ftgz" "$_fdir/frp_sha256_checksums.txt" "$_fbase"

    _fx="$TMP/frp"
    rm -rf "$_fx"
    mkdir -p "$_fx"
    tar -xzf "$_ftgz" -C "$_fx" || die "解压 frp 失败"
    _fsrc=$(find "$_fx" -type f -name frps | head -n 1)
    [ -n "$_fsrc" ] || die "压缩包里没找到 frps"
    cp -f "$_fsrc" "$FRP_BIN"
    chmod 0755 "$FRP_BIN"
    _fbinver=$(printf '%s' "$_fbase" | sed 's/^frp_//; s/_linux_.*$//')
    ok "二进制 $FRP_BIN（v$_fbinver）"

    mkdir -p "$FRP_ETC"
    if [ -f "$FRP_TOKEN_FILE" ]; then
        _ftoken=$(cat "$FRP_TOKEN_FILE")
        ok "沿用已有 token"
    else
        _ftoken=$(dd if=/dev/urandom bs=24 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')
        printf '%s' "$_ftoken" > "$FRP_TOKEN_FILE"
        chmod 0600 "$FRP_TOKEN_FILE"
        ok "生成 token 并存到 $FRP_TOKEN_FILE"
    fi

    cat > "$FRP_CONF" <<EOF
# frps 配置（oneclick-all.sh 生成；改完 rc-service frps restart）
bindAddr = "0.0.0.0"
bindPort = $_fport

auth.method = "token"
auth.token = "$_ftoken"

log.level = "info"
log.maxDays = 7

# 需要按域名代理 HTTP/HTTPS 时打开（各占一个额外端口）：
# vhostHTTPPort = 8080
# vhostHTTPSPort = 8443

# 本机管理面板，只监听回环：
# webServer.addr = "127.0.0.1"
# webServer.port = 7500
# webServer.user = "admin"
# webServer.password = "换成你的密码"

# 限制客户端能映射的端口段：
# allowPorts = [
#   { start = 20000, end = 30000 }
# ]
EOF
    chmod 0644 "$FRP_CONF"

    cat > /etc/init.d/frps <<EOF
#!/sbin/openrc-run
name="frps"
description="frp server"

command="$FRP_BIN"
command_args="-c $FRP_CONF"
command_background="yes"
pidfile="/run/frps.pid"

output_log="/var/log/frps.log"
error_log="/var/log/frps.log"

depend() {
    need net
}

start_pre() {
    checkpath --file --owner root --mode 0640 /var/log/frps.log
}
EOF
    chmod 0755 /etc/init.d/frps
    rc-update add frps default >/dev/null 2>&1 || true
    if ! rc-service frps restart >/dev/null 2>&1; then
        rc-service frps start >/dev/null 2>&1 || warn "frps 启动失败，看 /var/log/frps.log"
    fi
    sleep 1
    if rc-service frps status >/dev/null 2>&1; then
        ok "frps 运行中，端口 $_fport"
    else
        warn "frps 状态异常，看 /var/log/frps.log"
    fi
    FRP_PORT_USED=$_fport
    FRP_TOKEN_USED=$_ftoken
}

# ---------- 汇总 ----------
summary() {
    printf '\n'
    printf '%s================= 安装结果 =================%s\n' "$C_G" "$C_0"
    if [ -n "$PUBLIC_IP" ]; then
        printf '公网 IP      : %s\n' "$PUBLIC_IP"
    fi

    printf '\n[Xray]\n'
    if [ "$DO_XRAY" = 1 ]; then
        printf '  状态       : 已装（OpenRC 服务名 xray）\n'
        printf '  节点清单   : /usr/local/etc/xray/nodes.conf\n'
        printf '  管理入口   : sh %s/xray-alpine-oneclick.sh\n' "$LOCAL_SCRIPT_DIR"
        printf '  只看链接   : sh %s/xray-alpine-oneclick.sh list\n' "$LOCAL_SCRIPT_DIR"
    else
        printf '  状态       : 已跳过（--no-xray）\n'
    fi

    printf '\n[allwebproxy]\n'
    if [ "$DO_AWP" = 1 ]; then
        printf '  状态       : 已装（OpenRC 服务名 allwebproxy）\n'
        printf '  地址       : %s\n' "$AWP_PUBLIC_BASE_USED"
        printf '  端口       : %s\n' "$AWP_PORT_USED"
        if [ -n "$AWP_KEY" ]; then
            printf '  API key    : %s\n' "$AWP_KEY"
        else
            printf '  API key    : （没读到，服务可能没起来，看日志）\n'
        fi
        printf '  状态目录   : %s\n' "$AWP_STATE"
        printf '  日志       : /var/log/allwebproxy.log\n'
    else
        printf '  状态       : 已跳过（--no-awp）\n'
    fi

    _sip=$PUBLIC_IP
    if [ -z "$_sip" ]; then
        _sip="<服务器公网IP>"
    fi

    printf '\n[frps]\n'
    if [ "$DO_FRP" = 1 ] && [ "$FRP_SKIPPED" != 1 ]; then
        printf '  状态       : 已装（OpenRC 服务名 frps）\n'
        printf '  端口       : %s\n' "$FRP_PORT_USED"
        printf '  token      : %s\n' "$FRP_TOKEN_USED"
        printf '  配置       : %s\n' "$FRP_CONF"
        printf '  日志       : /var/log/frps.log\n'
        printf '\n  客户端 frpc.toml 示例：\n'
        printf '    serverAddr = "%s"\n' "$_sip"
        printf '    serverPort = %s\n' "$FRP_PORT_USED"
        printf '    auth.method = "token"\n'
        printf '    auth.token = "%s"\n' "$FRP_TOKEN_USED"
    elif [ "$DO_FRP" = 1 ]; then
        printf '  状态       : 跳过（该架构没有 frp 发行包）\n'
    else
        printf '  状态       : 已跳过（--no-frp）\n'
    fi

    printf '\n常用命令：\n'
    printf '  rc-service xray status        rc-service allwebproxy status     rc-service frps status\n'
    printf '  rc-service frps restart       /etc/init.d/frps\n'
    printf '\n如果开了云厂商安全组或本机防火墙，记得放行上面这些端口。\n'
    printf '%s============================================%s\n' "$C_G" "$C_0"
}

# ---------- 主流程 ----------
TMP=$(mktemp -d 2>/dev/null || printf '/tmp/oneclick-all.%s' "$$")
mkdir -p "$TMP"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT INT TERM HUP

section "oneclick-all.sh v1.0 —— Xray + allwebproxy + frps"
install_deps
detect_arch

if [ "$DO_XRAY" = 1 ]; then
    install_xray
else
    warn "跳过 Xray（--no-xray）"
fi

if [ "$DO_AWP" = 1 ]; then
    install_awp
else
    warn "跳过 allwebproxy（--no-awp）"
fi

if [ "$DO_FRP" = 1 ]; then
    install_frp
else
    warn "跳过 frps（--no-frp）"
fi

summary
