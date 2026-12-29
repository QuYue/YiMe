# YiMe（岳明输入法）

**YueMing Input Method Engine**

YiMe（中文名：**岳明输入法**）是**专门为小鹤输入法服务的 macOS 中文输入法**，基于 [鼠鬚管 / Squirrel 1.1.2](https://github.com/rime/squirrel) 与 [Rime 输入法引擎](https://rime.im) 维护的个人分支。共内置三种输入方案：**小鹤音形**、**小鹤双拼**、**雾凇拼音（全拼）**——前两者对应小鹤输入法的音形与双拼形态，雾凇拼音用于全拼场景。

- 英文界面显示 **YiMe**，中文界面显示 **岳明输入法**（繁中：岳明輸入法）；
- app 文件名、可执行名与 Bundle ID 仍为 `YiMe` / `com.quyue.inputmethod.yime`；
- 独立数据目录 `~/Library/Yime`，与官方鼠须管 `/Library/Input Methods/Squirrel.app`、`~/Library/Rime` 完全隔离；
- 无 Sparkle、无自动更新，是否更新完全由你决定。

**当前版本**：`yime-2.0.0`（YiMe 2.0 大版本；基于上游 Squirrel 1.1.2。早期版本采用 `yime-<上游版本>-rN`，自 2.0.0 起采用独立语义化版本，tag 为 `yime-<版本>`）。

### 三种输入方案

| 方案 | schema id | 定位 |
|---|---|---|
| 小鹤音形 | `flypy` | 小鹤音形码（音码 + 形码）；行内首选、隐藏首候选、方案菜单「字 / 码」、`` ` `` 补全码、候选框展开 |
| 小鹤双拼 | `double_pinyin_flypy` | 小鹤双拼 + 雾凇词库；`` ` `` 小鹤形辅码筛选与形码提示；候选框展开 |
| 雾凇拼音（全拼） | `rime_ice` | 全拼 + 雾凇词库；与双拼共用词库；候选框展开 |


## 功能

### 两行方案菜单与按方案设置

按 **Ctrl 加反引号键**（`` ` ``，数字 1 左边那个键）或 **F4** 打开 YiMe 自绘的两行方案菜单（打开时会先清掉当前组合输入）：

- **第一行**：所有已安装方案；当前方案置顶，其余按最近使用排序。`← / →` 移动高亮，第二行同步显示当前高亮方案的设置缩写。
- **第二行（折叠）**：例如 `中 / 简 / 字`、`中 / 简 / 单`、`中 / 简 / 词`。按 `↓` 进入设置行并展开为 `1 中 → A`、`2 简 → 繁`、`3 单 → 词` 等；第一行数字隐藏，被修改方案前显示 `▾`。
- 第一行按空格、回车、数字键或鼠标点击：切换方案并关闭菜单。
- 第二行按 `← / →` 选择设置项，按空格、回车、数字键或鼠标点击切换，菜单保持打开；按 `↑` 回到第一行并折叠；按 `Esc` 关闭。

三套方案的默认设置：

| 方案 | 默认折叠显示 | 展开设置项 |
|---|---|---|
| 小鹤音形（`flypy`） | `中 / 简 / 字` | `中 → A`、`简 → 繁`、`字 → 码` |
| 小鹤双拼（`double_pinyin_flypy`） | `中 / 简 / 单` | `中 → A`、`简 → 繁`、`单 → 词` |
| 雾凇拼音（`rime_ice`） | `中 / 简 / 词` | `中 → A`、`简 → 繁`、`词 → 单` |

- 设置按方案保存到 `~/Library/Yime/schema_settings.json`（首次修改设置时创建）；修改当前方案立即生效，修改未激活方案只保存，切换到该方案或重启后应用。删除该文件可让全部方案恢复默认值。
- `search_single_char` 的两种状态统一显示为 `词 / 单`；旧配置里的 `正常 / 单字` 会在菜单中自动映射显示。
- 在 Electron / Chromium 宿主（如 DeepSeek Harness、Edge）中，菜单打开期间会临时使用零宽标记文本并吞掉方向键的 responder command，避免方向键同时移动外部光标；信息、Safari、文本编辑等原生应用不受影响。

### 小鹤音形（`flypy`）

- **行内首选 + 隐藏首候选**：第 0 页隐藏候选窗第一项并**重新从 1 编号**。
  - 输入 `d`（候选 的/打）：行内显示「的」，候选窗显示「1 打」；按 `1` 或鼠标点「1 打」上屏「打」；
  - 输入 `ni`（只有一个候选 你）：行内显示「你」，**整个候选窗隐藏**；
  - 只在候选窗第一页生效，翻页后正常。
- **方案菜单「字 / 码」**（按 Ctrl 加反引号键 `` ` `` 或 F4 打开两行方案菜单；折叠显示 `中 / 简 / 字`，展开设置项为 `字 → 码`）：
  - **字（默认）**：行内首选 + 候选窗隐藏首项并从 1 编号，即上面的 YiMe 模式；
  - **码**：编码行内（如 `d` 显示 `d`）+ 候选窗正常（如「1 的」「2 打」），即鼠须管默认音形模式；
  - 切换立即生效；设置按方案保存，未保存过设置时默认回到「字」。
- **`` ` `` 补全码/万能键自动按「码」显示**：输入中含 `` ` `` 时，即使当前在「字」模式，也临时按「码」模式处理——行内显示原始编码（如 ``d` ``、``ni` ``、``d`bu``），候选窗正常显示全部候选（不隐藏首项、不重新编号）；提交/清空/删除 `` ` `` 后恢复「字」模式。

对应配置（`~/Library/Yime/flypy.custom.yaml`）：

```yaml
patch:
  "switches":
    - name: inline_code
      reset: 0
      states: ["字", "码"]
  "style/inline_candidate": true
  "style/inline_preedit": true
  "style/skip_first_candidate": true
```

### 小鹤音形 / 小鹤双拼 / 雾凇拼音（全拼）展开候选框

- 对 `flypy`（小鹤音形）、`double_pinyin_flypy`（小鹤双拼）与 `rime_ice`（雾凇拼音/全拼）生效；
- `flypy` 在「字」模式下展开时仍遵循隐藏首项规则（首候选已在行内显示，网格从第二候选起、从 1 编号）；在「码」模式或输入含 `` ` `` 时显示全部候选；
- 单行候选时按 `↓` 展开为 **4 行 × 5 列**视口（最多 20 个候选，不足不补空位）；
- 高亮行显示 `1–5` 编号，其他行不显示编号；
- 单行与展开后的键盘/鼠标操作：
  - 单行且行内光标在编码末尾时，`← / →` 在候选间移动；最左再按 `←` 交给 Rime 按音节回退行内光标；最右再按 `→` 展开并前进到下一个候选；
  - `↓ / ↑`：展开后逐行移动高亮；到可见区域边缘继续按会滚动候选表；在首行顶部再按 `↑` 折叠回单行；
  - 展开后 `← / →` 按整张候选表顺序前后移动：行末接到下一行首，行首接到上一行末；在第一行第一个再按 `←` 折叠回单行；
  - 数字键 `1–5`：选中高亮行对应列；
  - 鼠标点击任意可见候选：直接选中；
  - 输入字母/退格/空格/Esc 等：按 Rime 语义处理并刷新或收起；切换方案/清空输入也会折叠；
  - 下方空间不够时整个候选窗自动翻到输入位置上方。

对应配置（`flypy.custom.yaml`、`double_pinyin_flypy.custom.yaml`、`rime_ice.custom.yaml` 的 `patch:` 下）：

```yaml
  "style/expand_candidate_rows": 4   # 0 或未设置 = 关闭，恢复官方 ↓ 翻页行为
```

### 双拼辅码形码提示

- 仅小鹤双拼（`double_pinyin_flypy`）：输入候选后按 `` ` ``（小鹤形辅码引导符），候选后面会显示该候选**首字**的小鹤形码：

  例如输入 `ni` 后按 `` ` ``：`你 rx`、`尼 ub`、`泥 db`、`逆 zp`、`拟 fr`；继续输入 `rx` 仍照旧筛出「你」。

- 不按 `` ` `` 时不显示，不改变任何现有行为；
- 由独立显示滤镜 `~/Library/Yime/lua/flypy_shape_comment.lua` 实现，**不修改 `search.lua`**，也不改变候选筛选、排序和选词逻辑；
- 多字词显示首字的形码（与现有「只按候选首字筛选」一致）。

### 首次启动与右键菜单「更新词库…」

新用户安装后第一次选择 YiMe 时：

1. App 把内置的**配置种子**（三套方案 schema/custom、Lua 滤镜、符号表等，约 1.1MB）复制到 `~/Library/Yime`；若已有用户配置则跳过，不覆盖；
2. 检测到缺少词库数据时，自动弹出「首次启动设置」进度窗口（阶段文字 + 进度条 + 下载百分比）；
3. 下载小鹤音形数据 `YiMe-data.zip`（约 1.5MB：`flypy.*.bin` 编译词典、`flypy_shape`/`flypydz` 表、`flypy_sys/full` 等），解压写入 `~/Library/Yime`；按顺序尝试 jsDelivr CDN、ghproxy 镜像、GitHub Release 直连，任一可用即可；
4. 从南京大学镜像下载雾凇词库 `full.zip`（约 15MB），解压同步 `cn_dicts/`、`en_dicts/`、`opencc/` 和 `rime_ice.dict.yaml`、`melt_eng.dict.yaml`、`radical_pinyin.dict.yaml`、`custom_phrase.txt`；
5. 完成后自动部署，方案菜单出现 **小鹤音形 / 小鹤双拼 / 雾凇拼音**。首次下载需要联网（小鹤音形数据走 jsDelivr / ghproxy / GitHub Release，雾凇词库走南京大学镜像）；失败可重试，或稍后右键「更新词库…」。

右键输入法图标 →「更新词库…」会重新执行同一套数据更新（小鹤音形数据 + 雾凇词库），之前自动备份雾凇词库到 `~/Library/Yime/backups/rime-ice-update-<时间戳>/`，不改动 `*.custom.yaml`、schema、用户词库/词频；成功后自动重新部署，成功窗口约 4 秒后自动关闭，失败时保留窗口并提示查看 `update-rime-ice.log`。

- `flypy_user.txt`、`flypy_top.txt`、`custom_phrase_double.txt` 只在缺失时创建模板，不覆盖已有用户内容；
- 小鹤音形官方程序本身仍按官方发布包手动更新；这里的自动更新只覆盖数据文件；
- 脚本：`~/Library/Yime/scripts/update-rime-ice.sh`，也可手动运行：

```bash
# 试运行（只下载对比，不改文件）
bash ~/Library/Yime/scripts/update-rime-ice.sh --dry-run

# 实际更新（加 --reload 会在同步完成后通知 YiMe 重新部署）
RIME_DIR="$HOME/Library/Yime" bash ~/Library/Yime/scripts/update-rime-ice.sh --apply --reload
```

- 日志：菜单「日志...」打开的目录里的 `update-rime-ice.log`；
- 回滚：把 `~/Library/Yime/backups/rime-ice-update-<时间戳>/` 中的内容拷回 `~/Library/Yime/` 对应位置后重新部署。

### 品牌与隔离

| 项目 | 值 |
|---|---|
| 中文名 | 岳明输入法（繁中：岳明輸入法） |
| 英文名 / 全称 | YiMe / YueMing Input Method Engine |
| Bundle ID | `com.quyue.inputmethod.yime` |
| 输入源 ID | `com.quyue.inputmethod.yime.Hans` / `.Hant` |
| 输入法连接名 | `com.quyue.inputmethod.yime_Connection` |
| 安装路径 | `/Library/Input Methods/YiMe.app` |
| 数据目录 | `~/Library/Yime` |
| 官方鼠须管 | `/Library/Input Methods/Squirrel.app`、`~/Library/Rime`（不读写） |

## 系统要求

- macOS 13.0 或更新（在 macOS 27.3 上开发与实测）；
- 从源码构建需要 Xcode（在 Xcode 27.3 上验证）。

> macOS 27 实测要求（代码里已设置）：
> - `CFBundleIdentifier` 必须包含 `.inputmethod.` 段，否则 `TISRegisterInputSource` 返回成功但输入源列表里找不到；
> - `InputMethodConnectionName` 必须是 `<BundleIdentifier>_Connection`，否则 `imklaunchagent` 会拒绝连接，切换后按键无反应。

## 下载安装（Apple Silicon）

当前 Release 提供 **Apple Silicon（arm64 / M 系列芯片）** 的 `.pkg` 安装包：

- Release 页面：https://github.com/QuYue/YiMe/releases/latest
- 附件：`YiMe-yime-2.0.0-macos-arm64.pkg`（约 28 MB）和对应的 `.sha256` 校验文件；首次启动还会自动下载 `YiMe-data.zip`（约 1.5MB）与雾凇词库（约 15MB）；
- 校验（可选）：下载后执行 `shasum -a 256 YiMe-yime-2.0.0-macos-arm64.pkg`，与 `.sha256`/Release 说明中的值比对；
- 安装：双击 `.pkg` → 输入管理员密码；会安装到 `/Library/Input Methods/YiMe.app` 并自动注册/启用输入源；随后从菜单栏输入法菜单选择 YiMe；
- **首次启动**：安装包自带三套方案的配置种子（不含大词库/用户词频/个人词库）；首次选择 YiMe 时会显示进度窗口，自动下载小鹤音形数据（`YiMe-data.zip`，jsDelivr CDN / GitHub 镜像回退）与雾凇词库（`full.zip`，南京大学镜像），完成后自动部署，直接得到三个输入方案。后续更新可右键「更新词库…」；
- **Gatekeeper 提示**：当前安装包为 ad-hoc 签名、**没有 Developer ID 签名和 Apple 公证**。若系统提示“无法打开”或“未验证的开发者”，可：
  - 在 Finder 中右键 `.pkg` → 打开；或
  - 在终端执行 `xattr -dr com.apple.quarantine ~/Downloads/YiMe-yime-2.0.0-macos-arm64.pkg` 后再双击；
  - 必要时到「系统设置 → 隐私与安全性」允许打开。
- 首次安装/覆盖安装后，若某些已打开的应用里按键无反应，请重启该应用或注销重新登录（IMK 端点缓存）。
- **架构**：当前 Release 安装包仅支持 arm64（Apple Silicon）；未提供 Intel/x86_64 安装包，其他架构需从源码构建。

## 构建

以下命令在 Squirrel 源码根目录执行；若使用项目工作区，源码目录为 `YiMe/upstream/squirrel/`。

```bash
# 1) 编译 Release app
make release

# 2) 预构建 SharedSupport（必须在签名前做）
APP="$PWD/build/Build/Products/Release/YiMe.app"
( cd "$APP/Contents/SharedSupport" && "../MacOS/YiMe" --build )

# 3) ad-hoc 签名（必须带 entitlements）
codesign --force --deep --sign - --entitlements resources/Squirrel.entitlements "$APP"
codesign --verify --deep --strict "$APP"
```

## 发布打包（维护者）

> 小鹤音形数据包同时保留在仓库 `dist/YiMe-data.zip`，首次启动优先从 jsDelivr CDN 获取（国内网络可达），并以 ghproxy 与 GitHub Release 作为回退；雾凇词库始终从南京大学镜像下载。

```bash
# 生成 app（内置配置种子）→ pkg
rm -f package/YiMe.pkg && make package

# 生成首次启动下载的小鹤音形数据包（约 1.5MB）
./scripts/make_data_package.sh

# 发布时需要上传到 Release 的两个文件：
#   package/YiMe.pkg                → YiMe-yime-<版本>-macos-arm64.pkg（例如 YiMe-yime-2.0.0-macos-arm64.pkg）
#   package/YiMe-data.zip           → YiMe-data.zip （请保持这个固定文件名）
```

`YimeSeed/`（配置）随 app 内置于 `Contents/Resources/YimeSeed`；小鹤音形静态数据在 `flypy-data/`，由 `make_data_package.sh` 打成 `YiMe-data.zip`，首次启动时下载；雾凇词库来自南京大学镜像，不进入本仓库。

## 快捷脚本

构建与安装脚本位于源码仓库的 `scripts/`（项目工作区对应 `YiMe/scripts/`，会自动定位 `upstream/squirrel`）：

```bash
# 编译 Release + 预构建 SharedSupport + ad-hoc 签名
./scripts/build.sh

# 校验并安装到 /Library/Input Methods/YiMe.app（需要管理员密码）
./scripts/install.sh
./scripts/install.sh --select        # 可选：安装后立即切换为 YiMe

# 卸载（默认保留 ~/Library/Yime；--purge-data 会同时删除用户数据）
./scripts/uninstall.sh
./scripts/uninstall.sh --purge-data
```

`install.sh` 会校验 Bundle ID、可执行名、输入源 ID、连接名与服务端类，并拒绝仍包含官方 Squirrel 输入源 ID 或 Sparkle 的产物；默认只注册并启用，不切换当前输入法；只操作 `/Library/Input Methods/YiMe.app`，不会碰官方 Squirrel。  
`uninstall.sh` 只删除 YiMe.app（可选删除 `~/Library/Yime`），不影响官方 Squirrel 与 `~/Library/Rime`。

测试记录见 [TESTLOG.md](TESTLOG.md)。

## 安装、注册与启用

> 不要使用 `make install-release`：它的 permission check 会改动整个 `/Library/Input Methods` 目录的归属，影响官方鼠须管和搜狗等输入法。请只安装 `YiMe.app`。

```bash
DEST="/Library/Input Methods/YiMe.app"
LOGIN_USER="$(stat -f%Su /dev/console)"

# 先退出正在运行的 YiMe
killall YiMe 2>/dev/null || true

sudo rm -rf "$DEST"
sudo ditto "$APP" "$DEST"
sudo chown -R root:wheel "$DEST"

# 注册（root）与启用（登录用户）
sudo "$DEST/Contents/MacOS/YiMe" --register-input-source
sudo -u "$LOGIN_USER" "$DEST/Contents/MacOS/YiMe" --enable-input-source

# 可选：立即切换为 YiMe
sudo -u "$LOGIN_USER" "$DEST/Contents/MacOS/YiMe" --select-input-source
```

安装后从「系统设置 → 键盘 → 输入法」或菜单栏输入法菜单选择 YiMe；首次启用会自动在 `~/Library/Yime` 部署。

**给旧应用刷新缓存**：macOS 的部分应用会缓存 IMK 端点。初次安装、覆盖安装或重命名连接后，若某个已经打开的应用里按键无反应，请重启该应用（或注销重新登录）再试；新打开的应用应正常。

## 从官方鼠须管迁移数据（可选）

第一次部署后 `~/Library/Yime` 会自动生成。若要复用原来的配置与词库：

```bash
# 先退出官方鼠须管；只复制用户数据，不复制 build/save/trash
rsync -a --exclude build --exclude save --exclude trash \
  ~/Library/Rime/ ~/Library/Yime/

# 小鹤音形词典没有源码 .dict.yaml，只有已编译好的 .bin，必须补回：
mkdir -p ~/Library/Yime/build
cp -p ~/Library/Rime/build/flypy.table.bin \
      ~/Library/Rime/build/flypy.reverse.bin \
      ~/Library/Rime/build/flypy.prism.bin ~/Library/Yime/build/

# 然后编辑 ~/Library/Yime/installation.yaml，把 installation_id 改成独立值
# 例如：installation_id: quyue_yime_mac
```

漏掉 `flypy.*.bin` 会导致 `flypy` 词典加载失败、候选不正确。

## 用户数据目录说明

`~/Library/Yime` 中常用的文件：

| 文件/目录 | 说明 |
|---|---|
| `squirrel.custom.yaml` | YiMe 的底座外观配置（沿用 `squirrel` 配置名） |
| `default.custom.yaml` | 方案列表、标点、按键绑定等全局配置 |
| `flypy.custom.yaml` | 小鹤音形配置（`字/码`、隐藏首候选） |
| `double_pinyin_flypy.custom.yaml` | 小鹤双拼配置（展开候选框、辅码源等） |
| `rime_ice.custom.yaml` | 雾凇拼音配置（展开候选框、开关等） |
| `lua/flypy_shape_comment.lua` | 双拼辅码形码提示滤镜 |
| `scripts/update-rime-ice.sh` | 数据更新脚本（小鹤音形数据 + 雾凇词库） |
| `backups/rime-ice-update-*` | 词库更新前的自动备份 |

修改 `*.custom.yaml` 后，在菜单点击「重新部署」（或重新选择方案/重启 YiMe）使其生效。

## 卸载与回滚

```bash
killall YiMe 2>/dev/null || true
sudo rm -rf "/Library/Input Methods/YiMe.app"
# 如需一并删除用户数据（可选）：
# rm -rf ~/Library/Yime
```

然后注销重新登录。官方 `/Library/Input Methods/Squirrel.app` 与 `~/Library/Rime` 全程不受影响，可随时切回官方 Squirrel。

- 代码回滚：`git checkout` 到任意历史提交；
- 词库回滚：使用 `~/Library/Yime/backups/rime-ice-update-<时间戳>/` 中的备份。

## 目录结构（源码）

| 路径 | 说明 |
|---|---|
| `sources/` | Swift 源码（`SquirrelInputController.swift`、`SquirrelPanel.swift`、`SquirrelView.swift`、`SquirrelTheme.swift`、`SquirrelApplicationDelegate.swift` 等） |
| `resources/` | `Info.plist`、`InfoPlist.xcstrings`、`Localizable.xcstrings`、图标 |
| `librime/` | librime 子模块（预编译二进制与头文件） |
| `plum/` | 输入方案/数据依赖 |
| `scripts/`、`package/`、`Makefile` | 构建与打包脚本 |

新增主要逻辑：

- 小鹤音形隐藏首候选、方案菜单 `字/码`：`SquirrelTheme.swift`、`SquirrelPanel.swift`、`SquirrelInputController.swift`；
- 两行方案菜单、按方案设置保存、DSH/Electron 方向键兼容：`SquirrelInputController.swift`、`SquirrelConfig.swift`、`SquirrelPanel.swift`；
- 双拼/全拼展开候选框：`SquirrelInputController.swift`、`SquirrelPanel.swift`；
- 右键菜单「更新词库…」与进度窗口：`SquirrelInputController.swift`、`SquirrelApplicationDelegate.swift`、`Localizable.xcstrings`；
- 中文名本地化：`InfoPlist.xcstrings`、`Localizable.xcstrings`。

## 许可与致谢

本项目基于 [rime/squirrel](https://github.com/rime/squirrel) 与 [Rime 输入法引擎](https://rime.im)（GPLv3），保留上游版权与许可；本分支的修改同样遵循 GPLv3，详见源码目录中的 `LICENSE.txt`。

感谢 RIME Developers、Squirrel、librime、鼠须管及各开源输入方案作者的长期工作。
