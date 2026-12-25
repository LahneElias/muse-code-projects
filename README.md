# Muse Code Projects

这是吴林与 Muse 协作开发的代码项目总仓库。以后每个新建或启动的代码项目，都按项目名放在一个独立的顶层文件夹中，并纳入 Git 版本管理。

## 仓库结构

每个项目一个顶层文件夹，文件夹名即项目名（英文小写加连字符），例如：

```text
muse-code-projects/
├── README.md
├── .gitignore
├── <project-name>/
│   ├── README.md
│   └── ...
└── <another-project>/
    ├── README.md
    └── ...
```

每个项目文件夹内应有自己的 `README.md`，说明项目用途、运行方式和验证方式。

## 项目索引

| 项目 | 用途 | 入口 |
|---|---|---|
| `residential-proxy-port-helper` | Windows 本地代理端口小助手历史版本归档（v1–v5） | [`residential-proxy-port-helper/README.md`](residential-proxy-port-helper/README.md) |

## 提交规范

- 每完成一个可独立验证的改动（一个功能、一次修复、一次重构或一次配置变更）提交一次，不把多个不相关改动混在同一提交。
- 提交前检查变更范围，确认无密钥、Token、密码等敏感信息，并运行项目已有的构建或测试命令，全部通过后方可提交。
- 提交信息采用 Conventional Commits：`<type>(<scope>): <简短中文描述>`，正文说明改了什么、为什么改。
- 每次提交后立即推送，并回报提交短哈希、提交说明和推送结果。
- 禁止强制推送、改写已推送提交或改写历史；遇到认证失败、分支冲突或远端拒绝时停止推送并如实报告。

## 运行方式

本仓库本身不直接运行。进入具体项目文件夹，按该项目 `README.md` 中的说明安装依赖、运行和验证。

## 许可证

MIT，见 [`LICENSE`](LICENSE)。
