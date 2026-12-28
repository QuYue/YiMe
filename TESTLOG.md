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
