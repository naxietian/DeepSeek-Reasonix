# 个人构建、升级与回滚指南

这份文档给“自己改、自己编译、自己用”的 Reasonix 用法：

- 源码以你的 fork 为主：`git@github.com:naxietian/DeepSeek-Reasonix.git`，分支 `main-v2`
- 本地源码目录：`D:\develop\reasonix-dev`
- 构建缓存/工具目录：`D:\develop\reasonix-build`
- 安装包与备份目录：`D:\develop\reasonix-backups`
- 实际安装目录：`D:\Reasonix`（升级不会卸载，数据保持在用户目录）

> 提醒：本仓库构建出来的安装包没有上游发布证书。自己用没问题；如果分发给别人，
> Windows 可能提示“未知发布者”，且某些安全软件会对未签名程序更敏感（见“已知限制”）。

---

## 1. 已经包含的自定义修改

`main-v2` 相对上游 `studio` 只保留三处修复/调整，每次构建都会带上：

1. **长会话标题不再压住侧栏按钮**
   - `desktop/frontend/src/styles.css`：`.topicbar > .tooltip-trigger { flex: 0 0 auto; }`
   - `desktop/frontend/src/__tests__/app-chrome-tabs.test.ts`：静态断言防止规则丢失
2. **初始资源包预算随修复微调**
   - `desktop/frontend/scripts/check-bundle-budget.mjs`：`rawInitialBudgetKiB` 2060.5 → 2060.7
3. **快捷方式迁移后保留工作目录**
   - `desktop/internal/appidentity/identity_windows.go`：`IShellLinkW::SetPath` 改目标后补回原
     `WorkingDirectory`（Windows 会在目标变化时重置工作目录）
   - 对应单测在 `desktop/internal/appidentity/identity_windows_test.go`

提交记录：`9aba490`（长标题）、`166283d`（快捷方式）、以及后续的脚本/文档提交。

---

## 2. 第一次使用

打开 **PowerShell 7**（`pwsh`）或普通 `cmd`，进入 `D:\develop\reasonix-dev`：

```bat
cd /d D:\develop\reasonix-dev
scripts\personal.cmd build 1.39.13
```

第一次构建会自动完成：

- 用 hoisted 方式安装桌面端 pnpm 依赖到仓库 `desktop/` 下（下载约 575 个包）
- 下载 Electron 运行时（约 120 MB）到 `D:\develop\reasonix-build\cache\electron`
- 首次 Go 构建会自动取 `go1.26.10` 工具链（约 70 MB，来自 goproxy.cn）
- 跑快速回归测试（前端 2 个 + Go 1 个）
- 构建 Windows 安装包与便携包，并归档到 `D:\develop\reasonix-backups\installers\v1.39.13`

输出在：

- `dist\Reasonix-windows-amd64-installer.exe`
- `dist\Reasonix-windows-amd64.zip`
- 归档：`D:\develop\reasonix-backups\installers\<版本>\`（含 `SHA256SUMS.txt`）
- 构建日志：`D:\develop\reasonix-build\logs\build-<版本>-<时间>.log`

构建期间不要改仓库文件；如需保留未提交改动，先 `git commit`。构建会把当前 `git HEAD`
打进版本信息；工作区有未提交改动时 revision 会带 `+dirty` 后缀（个人使用不影响）。

---

## 3. 日常命令

### 3.1 测试

```bat
scripts\personal.cmd test          :: 快速回归（前端 2 个 + Go 1 个）
scripts\personal.cmd test -Full    :: 再加 go vet/build、前端完整 CI 测试计划、Electron 类型检查/构建等
```

`-Full` 会跑前端 561 条 CI 测试（约 10 分钟），并自动注入 `scripts\locale-shim.mjs`
（中文 Windows 下把测试环境 locale 固定为 en-US，否则部分断言英文 label 的用例会失败）。

### 3.2 构建新版本

```bat
scripts\personal.cmd build 1.39.14
```

- 版本号可写 `1.39.14` 或 `v1.39.14`；允许 `-preview` / `-beta` 之类后缀
- 构建前会把 `dist\` 里现有安装包按上次 `state\last-build.json` 的版本归档
- 构建后自动校验 zip、计算 SHA256、归档新版本并写入 `state\last-build.json`
- 可选：`-SkipTests`、`-NoDeps`、`-SkipBackup`、`-SelfSign`

### 3.3 升级

1. **先备份数据**（推荐每次升级前做）：

   ```bat
   scripts\personal.cmd backup
   ```

   备份到 `D:\develop\reasonix-backups\data\<时间戳>\`。默认跳过可再生的缓存
   （`%APPDATA%\reasonix\cache`、`%LOCALAPPDATA%\reasonix\updates`），约 1.3 GB；
   用 `backup -Full` 可全量（约 1.7 GB）。
2. 直接运行 `dist\Reasonix-windows-amd64-installer.exe`，按提示安装到原目录即可。
   不要先卸载，也**不需要删除用户数据**。
3. 验证版本：看 `D:\Reasonix\current.json` 的 `activeVersion`，或应用内“关于”。
4. 数据默认在：
   - `%APPDATA%\reasonix`（会话、项目、MCP 配置等）
   - `%LOCALAPPDATA%\reasonix`（更新器、检索缓存等）
   - `%USERPROFILE%\.reasonix`（锁/少量状态）

### 3.4 回滚

```bat
scripts\personal.cmd rollback            :: 列出已归档版本与当前安装版本
scripts\personal.cmd rollback v1.39.12   :: 关闭 Reasonix 并安装归档中的 v1.39.12
```

- 回滚脚本会先尝试正常关闭 Reasonix，再运行归档安装包；安装器做的是覆盖安装，不主动清数据。
- 如果新版本已经升级过数据格式、而你想完整退回，先关闭 Reasonix，再把最近一次备份里的
  `roaming\reasonix` 复制回 `%APPDATA%\reasonix`、`local\reasonix` 复制回
  `%LOCALAPPDATA%\reasonix`，`home\.reasonix` 复制回 `%USERPROFILE%\.reasonix`。
  更稳妥的顺序是：回滚前先 `backup`，再安装旧版本，确认可用后再决定是否恢复旧数据。

> 备份里包含会话内容和配置（可能含凭据），请只放在本机/可信位置，不要上传到公共仓库。

---

## 4. 脚本与目录清单

| 路径 | 作用 |
| --- | --- |
| `scripts\personal.cmd` | 统一入口：`build` / `test` / `backup` / `rollback` |
| `scripts\personal-common.ps1` | 工具定位（Go/Node/pnpm/Git Bash/NSIS）与持久缓存环境变量 |
| `scripts\build-personal.ps1` | 依赖准备、快速测试、调用 `desktop-build.sh`、归档产物、可选自签名 |
| `scripts\test-personal.ps1` | 快速/完整本地测试，前端 CI 测试计划带 locale shim |
| `scripts\backup-personal.ps1` | 备份用户数据（robocopy，默认跳过 cache/updates） |
| `scripts\rollback-personal.ps1` | 列出/回滚归档安装包 |
| `scripts\locale-shim.mjs` | 测试时把 Node 环境 locale 固定为 en-US |
| `D:\develop\reasonix-build\` | 工具与缓存：`cache`（pnpm/Go/Electron）、`temp`、`logs`、`state`、`tools\nsis-msys` |
| `D:\develop\reasonix-backups\` | `installers\<版本>\` 与 `data\<时间戳>\` |

工具链默认位置（可用环境变量覆盖）：

- Go：`D:\develop\go\bin\go.exe`（脚本内固定 `GOTOOLCHAIN=go1.26.10`）
- Node：`C:\nvm4w\nodejs\node.exe`
- pnpm：`D:\develop\pnpm\pnpm.exe`（10.34.5）
- Git Bash：`D:\develop\Git\bin\bash.exe`
- NSIS：`D:\develop\reasonix-build\tools\nsis-msys\clang64\bin\makensis.exe`（v3.12）
- 覆盖变量：`REASONIX_GIT_BASH`、`REASONIX_NSIS_BIN`、`REASONIX_GO_TOOLCHAIN` 等。

---

## 5. 为什么脚本里做了这些处理

这些是在这台机器上实际构建时踩过的坑，脚本已经固定处理：

1. **Git Bash 必须在完整权限下调用**：受限环境里 MSYS 建信号管道会失败（`couldn't create
   signal pipe, Win32 error 5`）；从普通 PowerShell 正常运行时不受影响。
2. **pnpm 依赖用 hoisted 布局**：Node 24 对 pnpm 的 junction 路径处理不稳，`tsx`/`esbuild`/
   `playwright-core` 会解析失败；`--config.node-linker=hoisted --config.package-import-method=copy`
   可稳定工作。脚本发现不是 hoisted 就会重装。
3. **所有缓存/临时目录放到 D 盘 `reasonix-build`**：避免占用 C 盘，也避开安全软件对未签名
   程序写入 `C:\Users\...` 的拦截（见下节）。
4. **Go 固定 1.26.10**：仓库的 `go.mod` 要求 `go 1.26.0` / `toolchain go1.26.10`，而本机装的是
   1.27.5；1.27 改变了 `net/http` 的错误类型，会让 `internal/provider` 的 HTTP/2 诊断测试误报。
   脚本设置 `GOTOOLCHAIN=go1.26.10` + `GOPROXY=https://goproxy.cn,direct` 自动取对应工具链。
5. **测试 locale 固定 en-US**：中文 Windows 下 `navigator.language=zh-CN`，部分前端测试断言
   英文 aria-label 会失败；`NODE_OPTIONS=--import .../locale-shim.mjs` 与 CI（Ubuntu）一致。
6. **`desktop-build.sh` 需要 git 仓库**：它从 `git rev-parse HEAD` 生成 revision；本仓库是正常
   git clone，所以不需要额外处理。

---

## 6. 已知限制（本机全量测试的结论）

我们在这台机器上跑过完整测试与打包，结论如下——脚本默认只跑“与个人改动相关且稳定”的检查；
下面这些失败属于**环境/平台差异**，不是这次改动引入的：

- **前端**：CI 测试计划 561/561 通过（加 locale shim）；`app-chrome-tabs.test.ts` 75 项、
  `topicbar-region.test.tsx` 全部通过。
- **Electron**：`typecheck`、`build` 通过；Electron 侧 323 个测试里 7 个在 Windows 上失败：
  6 个是 POSIX 路径断言（CI 在 Ubuntu 上跑），1 个依赖 `TEMP` 写临时目录（把 TEMP 指到可写目录
  后通过）。
- **桌面 Go**：`go vet ./...`、`go build ./...` 通过；分组测试里 A-B 组有 2 个上传测试因缺少
  `SeCreateSymbolicLinkPrivilege`（非管理员）失败，C 组 1 个同样原因；D 组 `winuninstall` 的
  3 个用例因向 `HKCU` 写注册表被安全软件拦截失败；T-Z 组有 1 个 watcher 时序用例在整包并发下
  偶发失败（单独跑通过）。其余分组（历史 4 组、E-H、I-M、N-P、Q-S、boot 339 项、ConPTY 探针、
  worktree 单测）通过。
- **根 Go 全量 `go test ./...`**（Linux CI 才全量跑；Windows CI 是分组跑）：在修正 `GOTOOLCHAIN`
  与绕过配置锁后，仍有若干环境性失败：
  - 约 20+ 个用例要求创建符号链接（缺权限）；
  - 向 `HKCU`/用户目录写注册表/文件被联想电脑管家（火绒引擎）拦截（旧版签名程序可写，新编译的
    未签名 Go 程序被拦；本机 `reasonix-build` 的缓存都在 D 盘，构建本身不受影响）；
  - 2 个 WebFetch SSRF 用例受本机系统代理（127.0.0.1:7897）影响返回 EOF；
  - 1 个 e2ebench 用例写明 POSIX-only；
  - 其余多为上述失败的级联。
- **打包 Node 单测**：22/23 通过；1 个用 symlink 的 macOS 用例在 Windows 报 EPERM。
- 以上均已在 v1.39.12 构建的 `dist\TEST-REPORT.md` 中记录；v1.39.12 已在 VMware Win11
  虚拟机上完成覆盖升级与长标题修复验证。

> 如果你以后想让签名生效（消除“未知发布者”）：个人自用可用 `build -SelfSign`（只在本机账户
> 有效；证书在 `Cert:\CurrentUser\My`，自签名的根会导入当前用户受信任存储）；要对外分发则需
> 自己购买/申请代码签名证书，参考上游 `docs/CERTUM_SIGNING.md` 与 `scripts/sign-certum.ps1`，
> 但上游的 Certum/SignPath 账号不可复用。

---

## 7. 故障排查

| 现象 | 处理 |
| --- | --- |
| 提示 `newer version of pnpm` 或 `EPERM` | 确认在普通 PowerShell 7 / cmd 运行，不要在受限终端里跑；`scripts\personal.cmd` 会调用 `pwsh` |
| 依赖解析报错 `Cannot find module 'esbuild'` / `playwright-core` | 重新执行 `scripts\personal.cmd build <版本>`；脚本会检测非 hoisted 布局并重装依赖 |
| 提示 `required tool not found: ...` | 检查 Go/Node/pnpm/Git Bash/NSIS 路径，或用对应 `REASONIX_*` 环境变量指定 |
| 下载 Electron 很慢/失败 | 默认用 npmmirror；可先手动设置 `ELECTRON_MIRROR`（脚本会用你已有的值） |
| 构建报 `makensis` 相关错误 | 确认 `D:\develop\reasonix-build\tools\nsis-msys\clang64\bin\makensis.exe` 存在，或设置 `REASONIX_NSIS_BIN` 指向 NSIS 目录 |
| 构建后版本号带 `+dirty` | 工作区有未提交修改；`git add -A && git commit` 后再构建即可 |
| 旧安装包不见了 | 构建前会把它归档到 `D:\develop\reasonix-backups\installers\_previous-<时间>\`（若没有上次 state 记录）或上次版本目录；用 `personal.cmd rollback` 查看 |
| 升级后想退回 | `scripts\personal.cmd rollback v1.39.12`；若数据也要退回，按 3.4 节恢复备份 |
| 联想电脑管家弹窗拦截新编译程序 | 属于本机安全软件对未签名 Go 程序的行为；将 `D:\develop` 加入信任区，或忽略仅运行必要命令（生成安装包本身不依赖被拦截的测试） |

---

## 8. 发布/推送源码

本仓库远端就是你的 fork，无需同步上游：

```bat
cd /d D:\develop\reasonix-dev
git status
git add -A
git commit -m "Describe your change"
git push origin main-v2
```

如果以后需要取上游修复（上游仓库已归档，通常不需要）：

```bat
git remote add upstream https://github.com/DeepSeek-Reasonix/DeepSeek-Reasonix.git
git fetch upstream studio
git log --oneline main-v2..upstream/studio
git cherry-pick <需要的提交>
```
