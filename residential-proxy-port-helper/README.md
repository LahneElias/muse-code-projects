# Residential Proxy Port Helper

Windows 本地小助手：查询 Residential VPN 在本机监听的代理端口，并按触发文件执行关闭系统代理、应用 PAC 分流等动作，结果写入 JSON 文件供 Muse 读取。它不联网发送数据。

## 版本索引

> v6 为当前推荐版本；v1–v5.2 为历史归档，仅用于保留版本演进记录，不建议安装。

| 版本 | 路径 | 说明 | 状态 |
|---|---|---|---|
| v1 | [`versions/v1/`](versions/v1/) | 每 5 秒轮询查询 Residential VPN 本地监听端口，并写入结果文件 | 历史归档，不建议安装 |
| v2 | [`versions/v2/`](versions/v2/) | 改为按需触发，查询一次后返回，平时只等待 | 历史归档，不建议安装 |
| v3 | [`versions/v3/`](versions/v3/) | 增加 `close_system_proxy`，用于关闭系统代理 | 历史归档，不建议安装 |
| v4 | [`versions/v4/`](versions/v4/) | 增加 `apply_pac_proxy`，应用 PAC 分流：国内直连、国外走代理 | 历史归档，不建议安装 |
| v5 | [`versions/v5/`](versions/v5/) | 增加 Clash 7897 监听检测与 `foreign_port` 双代理跟随 | 历史归档，不建议安装 |
| v5.1 | [`versions/v5.1/`](versions/v5.1/) | 静默安装（隐藏计划任务）、端口探测改用 GetExtendedTcpTable 提速、PAC 单一真源生成、关闭系统代理同时清 AutoConfigURL | 历史归档，不建议安装 |
| v5.2 | [`versions/v5.2/`](versions/v5.2/) | 增加 5 秒看门狗自动修复端口漂移/PAC 丢失、managed 状态标记、触发器读取重试、卸载还原自有代理配置 | 历史归档，不建议安装 |
| v6 | [`versions/v6/`](versions/v6/) | 三态机（idle/managed/suspended）、双代理闭环与 Clash 优先链、三级验证、接管快照与幂等安装 | 当前推荐 |

归档说明：v4、v5 原代码中写死的个人用户目录路径，在公开归档时已改为当前用户目录的通用写法，功能不变。

## 运行方式（历史版本）

每个版本文件夹内有自己的 `README.txt`，包含安装、原理和卸载说明。历史版本仅供查阅演进；如需实际使用，应使用后续正式版本，并先阅读其 README。脚本未签名，修改系统代理的版本可能触发安全软件提示，请自行评估风险。

## 验证方式

- 核对各版本文件夹内文件齐全：安装脚本、卸载脚本、主脚本和 `README.txt`。
- 在 Windows 上安装某一版本后，按其 README 的触发方式写入触发文件，检查结果 JSON 的状态与端口是否与 Residential VPN 实际监听一致。

## 许可证

MIT，见仓库根目录 [`LICENSE`](../LICENSE)。
