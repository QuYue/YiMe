# YiMe TESTLOG（M4 全量测试记录）

- 日期：2026-12-28
- 环境：macOS 27.3（Apple Silicon），Xcode 27.3，librime 1.16.0
- 被测版本：`yime` 分支（`8d9428c`，含 `--reload` 通知修复）；已安装 `/Library/Input Methods/YiMe.app`，进程 PID 51571（测试期间）
- 官方基线快照：`verify/preinstall-20261228-172110/`（安装 YiMe 之前采集）
- 说明：CUA 的应用发现接口在当前环境超时，界面交互类用例使用 2026-12-28 用户在多轮验收中的实际手测结果；其余用例用 librime 查询、TIS/进程/哈希/日志自动校验。未单独执行的边角用例在表内明确标注，并列入 §4 可接受项。

## 1. 自动化校验

### 1.1 官方基线未变（D-02 / C-04 / C-05）

```text
$ (cd / && shasum -a 256 -c YiMe/verify/preinstall-20261228-172110/squirrel.sha256)
/Library/Input Methods/Squirrel.app/Contents/Info.plist: OK
/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel: OK

$ (cd ~/Library/Rime && shasum -a 256 -c YiMe/verify/preinstall-20261228-172110/rime-config.sha256)
127 个文件全部 OK（exit 0）
```

官方 Squirrel 进程在多次 YiMe 构建、覆盖安装、重启期间始终存活：
PID 38082，启动时间 `Mon Dec 28 17:21:41 2026`（测试结束仍为该 PID）。

### 1.2 librime 功能查询（用户数据目录副本）

```text
flypy d      -> 候选 的、打（原始候选；YiMe 隐藏首项由 Squirrel 层处理）
flypy ni     -> 候选 你（单候选）
flypy 方案菜单 -> 小鹤音形 / 中／简／字 / 小鹤双拼 / 雾凇拼音
double_pinyin_flypy ni    -> 你 尼 泥 逆 拟（无注释）
double_pinyin_flypy ni`   -> 你[rx] 尼[ub] 泥[db] 逆[zp] 拟[fr]
double_pinyin_flypy ni`rx -> 你[rx]（唯一）
rime_ice nihao            -> 你好 拟好 你 尼 泥 ...（共 29）
```

### 1.3 配置部署检查

- `~/Library/Yime/build/double_pinyin_flypy.schema.yaml: expand_candidate_rows: 4`
- `~/Library/Yime/build/rime_ice.schema.yaml: expand_candidate_rows: 4`
- `~/Library/Yime/build/flypy.schema.yaml` 无 `expand_candidate_rows`
- `flypy.schema.yaml` 的 `switches` 含 `inline_code: reset 0, states ["字","码"]`
- `double_pinyin_flypy.schema.yaml` 的 `filters` 含 `lua_filter@*flypy_shape_comment`
- `flypy`、`rime_ice` 的 filters 未含该滤镜（作用域正确）

### 1.4 `--reload` / C-08 修复验证

发现并修复：上游 `YiMe --reload`（以及 `--sync`）用两参数 `postNotificationName`，命令行进程退出前通知可能丢失，`last_build_time` 不变。改为 `deliverImmediately: true` 后复测：

```text
before=1798459761  after=1798459813   -> RELOAD OK（last_build_time 变化）
$TMPDIR/rime.squirrel 目录 mtime 前后均为 1798455643（官方 Squirrel 未重载）
```

同时说明：右键菜单「更新词库…」成功后由 App 内直接调用 `deploy()`，不依赖该通知。

### 1.5 图标与资源

- `resources/YiMe.icns`（152405 bytes）经 `iconutil -c iconset` 解包，含 16/32/128/256/512 及 @2x 全部尺寸；
- `resources/yime.pdf`（25980 bytes）存在；
- 已安装 app 的 `Info.plist`：`CFBundleIconFile = YiMe.icns`；`Contents/Resources/YiMe.icns`、`yime.pdf`、`zh-Hans.lproj`/`zh-Hant.lproj`/`en.lproj` 均在包内；
- 输入菜单图标/中文名显示由用户截图确认（「岳明输入法」）。

### 1.6 日志检查

- `~/Library/Logs/DiagnosticReports`：无 YiMe / Squirrel 崩溃报告；
- `YiMe` 统一日志中的 CFPasteboard 提示属于系统级启动噪声，未导致功能异常；
- Rime ERROR 中只有已知无害项：
  - `source file '~/Library/Yime/flypy.dict.yaml' does not exist.`（`flypy` 无源码词典，使用已编译 `.bin`；候选正常）；
  - 一次 deploy 时 `.../iCloud .../Rime/Sync: Operation not permitted`（同步目录权限；不影响输入、候选与构建完成，`last_build_time` 正常更新）。

## 2. 功能用例（F）

| ID | 结果 | 证据/说明 |
|---|---|---|
| F-01 | 通过（用户手测） | M3 验收：`d` 行内「的」，候选窗「1 打」 |
| F-02 | 通过（用户手测） | 按 `1` 上屏「打」 |
| F-03 | 通过（用户手测） | 鼠标点「1 打」上屏「打」 |
| F-04 | 通过（用户手测） | `ni` 候选窗整体隐藏 |
| F-05 | 代码审查（未单独手测） | 隐藏条件含 `page == 0`，翻页后走原生候选；可接受项 |
| F-06 | 代码审查（未单独手测） | 同上；最后一页不隐藏 |
| F-07 | 代码审查（未单独手测） | `candidates/comments/labels` 同步裁剪；可接受项 |
| F-08 | 通过 | 等同 F-04（`ni` 为单候选） |
| F-09 | 代码审查（未单独手测） | 高亮映射 `>0 ? -1 : 原值`，原 0 落到显示首项 |
| F-10 | 代码审查（未单独手测） | 数字键按显示编号拦截，超出显示数量吞掉；可接受项 |
| F-11 | 代码审查（未单独手测） | `style/skip_first_candidate=false` 时 skip=false；未单独切配置复测 |
| F-12 | 通过（用户手测） | 切到双拼/全拼不隐藏 |
| F-13 | 通过（用户手测） | 切回 flypy 隐藏恢复 |
| F-14 | 通过 | 多轮重启/覆盖安装后配置与行为保持 |
| F-15 | 代码审查（未单独手测） | 第 2 页以后 offset=0；可接受项 |
| F-16 | 通过（用户手测） | 方案菜单显示 `中／简／字`，切码后行内编码 + 候选正常 |
| F-17 | 通过（用户手测） | 码模式下 `ni` 行内 `ni`、候选「1 你」 |
| F-18 | 通过（用户手测） | 码模式数字/空格/鼠标走原生行为 |
| F-19 | 通过（用户手测） | 切回「字」立即恢复 |

## 3. 功能用例（E）、共存（C）、数据目录（D）

| ID | 结果 | 证据/说明 |
|---|---|---|
| E-01 | 通过（用户手测） | 双拼按 ↓ 展开 4×5，高亮行显示 1–5 |
| E-02 | 通过（用户手测） | 非底行 ↓ 下移一行、列不变 |
| E-03 | 通过（用户手测） | 底行 ↓ 内容上滚、高亮留底行、仍 4 行 |
| E-04 | 通过（用户手测） | ↑ 回滚；第一行再 ↑ 折叠 |
| E-05 | 通过（用户手测） | 全拼同样通过 |
| E-06 | 通过（用户手测） | flypy ↓ 不展开 |
| E-07 | 代码审查（未单独手测） | 沿用 Squirrel `show()` 的屏幕下边界翻转逻辑并传入展开后高度；可接受项 |
| E-08 | 通过（用户手测） | 展开态鼠标点不同行列选中正确 |
| E-09 | 通过（用户手测） | 数字 1–5 选高亮行对应列 |
| E-10 | 通过（用户手测） | 末尾再 ↓ 不越界；候选不足不补空位 |
| E-11 | 通过（用户手测） | 输入/退格/切方案/提交后收起；可再次展开 |
| E-12 | 代码审查（未单独手测） | 配置为 0 时 `expandCandidateRows>0` 不成立；未单独复测切换 |
| E-13 | 通过（用户手测） | ←/→ 行内移列，边界停住 |
| E-14 | 通过（librime 自动） | `ni` 候选注释为空 |
| E-15 | 通过（librime 自动） | `ni` 后按 ` 显示 rx/ub/db/zp/fr |
| E-16 | 通过（librime 自动） | `ni`rx` 仅「你」，注释 rx |
| E-17 | 通过（用户手测） | 右键菜单出现「更新词库…」 |
| E-18 | 通过（用户手测 + 日志/备份） | 更新成功两次，备份目录生成、日志同步完成、`last_build_time` 更新；用户随后验收进度窗口 |
| E-19 | 代码审查（未单独手测） | 确认框取消分支直接 return；未单独点取消验证 |
| C-01 | 通过（TIS 查询） | Squirrel 与 YiMe 输入源同时存在 |
| C-02 | 通过 | 多轮切换/选中 YiMe 与官方输入源，无崩溃 |
| C-03 | 代码审查 | 数据路径固定 `~/Library/Yime`；官方 `~/Library/Rime` 哈希始终未变 |
| C-04 | 未执行 | 未重装官方 Squirrel；只验证哈希未变与路径独立 |
| C-05 | 通过 | 多次覆盖安装/卸载重建 YiMe，官方哈希与进程未受影响 |
| C-06 | 通过 | 安装期间官方 Squirrel PID 38082 持续存活 |
| C-07 | 通过（部分） | 两个进程同时运行；`$TMPDIR/yime_launch.json` 与日志无 Problematic launch；未强制同时重启 |
| C-08 | 通过（自动） | 见 §1.4 |
| D-01 | 通过（用户手测 + 构建） | 迁移后三方案可用，`~/Library/Yime/build` 正常构建（7 个 schema） |
| D-02 | 通过（自动） | 见 §1.1（127 文件哈希 OK） |
| D-03 | 未执行 | 未在官方输入法中造词后审计 Yime；路径与哈希检查支持隔离 |
| D-04 | 未执行 | 未实际同步到 iCloud 验证两边合流；`installation_id: quyue_yime_mac` 独立 |
| D-05 | 未执行 | 删除 `~/Library/Yime` 重来属于破坏性测试，未做 |

## 4. 可接受项 / 后续可选

1. 未单独手测的边角项：F-05/F-06/F-07/F-09/F-10/F-11/F-15、E-07/E-12/E-19（主路径均已由用户验收，逻辑见代码审查）。
2. 未执行项：C-04（重装官方）、D-03/D-04/D-05；
3. 已知日志噪声：`flypy.dict.yaml` 不存在（设计如此，使用预编译 `.bin`）；iCloud Sync 目录权限导致的 deploy warning（不影响输入与构建）；
4. 稳定性：多次重启、覆盖安装、`--reload` 部署、词库更新、异常中断重启均未产生 YiMe 崩溃报告；无未处理的功能阻断问题。

## 5. 结论

- 主功能与回归路径通过；稳定性与隔离性自动校验通过；
- 剩余项均为未单独复测的边角路径或未执行的非阻断验证，记入可接受项；
- M4 结论：**通过（含上述可接受项）**。

## 6. 追加更新：音形补全码与展开（2026-12-28，版本 yime-1.1.2-r2）

- **补全码**：`flypy` 输入包含 `` ` `` 时，即使方案开关是「字」也临时按「码」处理：`inlineCode=true` → 行内显示编码、`inlineCandidate=false`、跳过 `skip_first_candidate`（候选窗正常显示全部候选）；删除 `` ` `` / 提交 / 清空后恢复「字」模式。
- **音形展开**：`flypy` 加入 `style/expand_candidate_rows` 白名单并在 `flypy.custom.yaml` 配置为 4；「字」模式第一页展开时通过 `expandedOffset=1` 继续隐藏首候选并从 1 编号；「码」模式或补全码期间 offset=0 显示全部候选。↑↓←→ 移动/滚动/折叠、数字键 1–5、鼠标点选的全局索引映射同步适配 offset。
- **验证（用户手测，2026-12-28）**：`flypy` 字模式 `d` 仍为行内「的」+ 候选「1 打」；输入 `` d` `` 行内显示编码 `d``、候选从「1 瘩」正常显示；删除 `` ` `` 恢复「字」；`flypy` 候选窗展开 4×5、↑↓←→、滚动、折叠、数字/鼠标选词均正常。
- **自动校验**：librime 查询 `flypy d` → 的/打、`flypy d`` → 408 个候选、`flypy ni`` → 28 个；`~/Library/Yime/build/flypy.schema.yaml` 含 `expand_candidate_rows: 4`。

## 7. 追加：r3 首次启动配置与数据下载（2026-12-28）

- 测试方式（不触碰真实 `~/Library/Yime`）：`YIME_USER_DIR=/tmp/yime-fresh-user` 启动新构建的 YiMe.app，`YIME_DATA_URL=file://.../YiMe-data.zip`；首次启动自动复制配置种子（约 1.1MB），弹出「首次启动设置」窗口，后台执行 `update-rime-ice.sh --apply`，从小鹤音形数据包与南京大学镜像下载并自动部署。
- 结果：
  - `/tmp/yime-fresh-user` 自动生成 `default.custom.yaml`、`flypy.custom.yaml`、`double_pinyin_flypy.custom.yaml`、`rime_ice.custom.yaml`、三套 schema、`lua/`、`scripts/`；
  - 下载后存在 `flypy.*.bin`、`flypy_shape/pydz` 表、`flypy_sys/full` 文本、`cn_dicts/`、`en_dicts/`、`opencc/` 及 `rime_ice.dict.yaml` 等；
  - `build/` 下成功构建 `flypy.table.bin`、`flypy_shape.table.bin`、`rime_ice.table.bin`、`double_pinyin_flypy.prism.bin` 等；
  - librime 查询验证：`flypy d` → 的/打；双拼 `ni`` → 你[rx]/尼[ub]…；全拼 `nihao` → 你好…；方案菜单显示 `小鹤音形 / 中／简／字 / 小鹤双拼 / 雾凇拼音`；
  - 测试 app 已退出；真实 `~/Library/Yime` 未被修改。
- 说明：首次启动在数据下载完成前会先尝试一次部署，日志中会出现缺少词典的暂时性报错；下载完成后的部署会重新构建成功（已由 build 输出与查询结果验证）。

## 8. r4：首次启动下载源回退与默认网络实测（2026-12-28）

- 背景：r3 首次启动默认从 GitHub Release 下载 `YiMe-data.zip`，本机 `curl` 直连 `github.com` 超时；改为按顺序尝试 jsDelivr CDN（仓库 `dist/YiMe-data.zip`）→ ghproxy.net → GitHub Release，`YIME_DATA_URL` 可覆盖。
- 自动测试（临时用户目录，不传 `YIME_DATA_URL`，使用默认源）：
  - `YIME_USER_DIR=/tmp/yime-fresh-user2` 启动构建的 YiMe.app；
  - `update-rime-ice.sh` 首选 `https://cdn.jsdelivr.net/gh/QuYue/YiMe@yime/dist/YiMe-data.zip?v=yime-1.1.2-r4` 下载成功（HTTP 200，1,541,620 bytes），随后雾凇词库从南京大学镜像下载成功；
  - `/tmp/yime-fresh-user2` 自动生成配置、`build/` 三套方案（`flypy.table.bin`、`rime_ice.table.bin`、`double_pinyin_flypy.prism.bin` 等）、`cn_dicts/` 等；首次启动进度窗口流程正常；
  - 测试 app 已退出，真实 `~/Library/Yime` 未被修改。
- 结论：在 GitHub 直连受限的网络下，首次启动仍可完成三套方案配置与构建；发布 r4 作为最新版本，r3 标记为历史（已撤回/不推荐）。

## 9. 2.0.0：两行方案菜单、设置持久化与 Chromium/Electron 兼容（2026-12-29）

- 测试方式：构建 `build/Build/Products/Release/YiMe.app`，用临时用户目录（`YIME_USER_DIR=/tmp/yime-schema-test*`，复制配置后启动）验证；未用测试写入真实 `~/Library/Yime`。Chromium 宿主用 Microsoft Edge + 本地 textarea 页面，原生对照用 TextEdit、Safari、信息。
- 两行方案菜单：
  - Ctrl 加反引号键与 F4 均可打开；打开时清空组合输入/preedit；不再出现 Rime switcher 的「方案菜单」标题，候选面板按两行渲染。
  - 第一行显示三套方案，当前置顶，其余按最近使用排序；左右移动高亮时第二行缩写同步更新；`↓` 后第一行数字消失、被修改方案前显示 `▾`，第二行展开为 `1 中 → A` 等；空格/数字可切换设置并保持菜单打开；`↑` 折叠回第一行；Esc/再次按热键关闭。
  - 设置保存：首次修改生成 `schema_settings.json`；修改当前方案立即生效；修改未激活方案不切换当前方案，切到该方案或重启后应用；三套方案分别验证通过。未发现崩溃，真实用户数据和默认配置未被测试改动。
  - 鼠标点击：第一行/第二行点击逻辑已实现（`SquirrelPanel` 的 schemaMenu 分支 → `view.click` → `schemaMenuClick`）；自动化环境无法向输入法候选面板注入真实点击，列为人工确认项。
- 导航：
  - 单行候选左右移动、最右展开并前进、最左交给 Rime 行内光标；修复 `soft_cursor` 值未变仍调用导致的高亮重置。
  - 展开网格支持行末→下一行首、行首→上一行末、上下滚动、首行第一个再按左折叠；数字与鼠标全局索引映射正常。
- Chromium/Electron 兼容：
  - 修复前在 Edge 的 textarea 中打开菜单按 `→`，菜单高亮移动的同时 selection 从 5 变 6（复现用户报告的 DSH 现象）。
  - 修复后同一测试：菜单打开期间方向键不再移动宿主选区，Esc 关闭后 selection 仍保持原值，文本内容不变。
  - 检测结果：`com.deepseek.dsh`、`com.microsoft.edgemac` → 需要占位；`com.apple.TextEdit`、`com.apple.Safari`、`com.apple.MobileSMS` → 不需要。TextEdit 打开菜单不插入 U+200B；仅在 Electron/Chromium 宿主使用 marked text 占位，并在关闭/切换时清除。
- 标签与配置：
  - `double_pinyin_flypy`、`rime_ice` 的 `search_single_char` 两态在菜单中显示 `词 / 单`；旧配置「正常/单字」自动映射；本机 custom/schema 与仓库 seed 中 `states` 已实际改为 `["词", "单"]`，`build/` 编译后的 schema 已验证。
  - 三套方案默认值：flypy 中/简/字；double_pinyin_flypy 中/简/单；rime_ice 中/简/词。删除 `schema_settings.json` 并重启后按默认值运行。
  - 种子 `double_pinyin_flypy.custom.yaml` 权限从 600 修复为 644，安装后 `/Library/Input Methods/YiMe.app/Contents/Resources/YimeSeed` 可读。
- 结论：上述自动化与复现测试通过；鼠标点击为唯一未由自动化验证的路径（需人工确认）。

## 10. 2.0.0 打包、资产与安装校验（2026-12-29）

- 版本来源：
  - `./scripts/build.sh` 成功，构建出的 `YiMe.app/Contents/Info.plist` 中 `CFBundleIdentifier = com.quyue.inputmethod.yime`、`CFBundleVersion = 2.0.0`；
  - `pkgutil --expand package/YiMe.pkg` 后 `PackageInfo` 显示 `version="2.0.0"`、bundle `CFBundleVersion="2.0.0"`；
  - 安装后 `pkgutil --pkg-info com.quyue.inputmethod.yime` 的 receipt 为 `version: 2.0.0`，`/Library/Input Methods/YiMe.app/Contents/Info.plist` 的 `CFBundleVersion` 为 `2.0.0`。
- 安装与运行：
  - 用 `installer -pkg release/YiMe-yime-2.0.0-macos-arm64.pkg -target /` 安装成功（退出码 0，安装器提示需重新登录以刷新输入法缓存）；
  - 安装后可执行文件 SHA-256 为 `06740ff27864a10e3e374dfdd1a48c792dde118be281835df9340d6201e67a9b`，与构建产物一致；
  - 手动启动 `/Library/Input Methods/YiMe.app/Contents/MacOS/YiMe` 后进程运行（PID 80683，2026-12-29 12:57:21），输入源仍为 `com.quyue.inputmethod.yime.Hans`；
  - 已安装的 `YimeSeed` 中，版本参数为 `?v=yime-2.0.0`，`double_pinyin_flypy.custom.yaml` 权限为 644（普通用户可读），`rime_ice` / `double_pinyin_flypy` 的 schema 与 custom 中的 `search_single_char` 均为 `词 / 单`。
- 真实用户数据：
  - `~/Library/Yime/schema_settings.json` 仍不存在，三套方案按默认值运行；
  - 本机 `double_pinyin_flypy` / `rime_ice` 的 custom 与 schema 中旧标签已替换为 `词 / 单`，未修改用户词库；
  - 已同步本机 `~/Library/Yime/scripts/update-rime-ice.sh` 的数据包缓存参数为 `?v=yime-2.0.0`。
- 发布资产：
  - `YiMe-yime-2.0.0-macos-arm64.pkg`：28 MB，SHA-256 `0701bfcf6566b3dfa8426542e8822cec1e0f29482aa0781f0234cc4bef52ee9f`；
  - `YiMe-data.zip`：1.5 MB（内容未变），SHA-256 `fe4df0e64bcca4a32665de980b7f1d78d2e7788fb316dd3badb5f6ce490ea100`。
- 结论：2.0.0 的应用、pkg、种子与安装后回执版本一致；安装包和运行环境校验通过。
