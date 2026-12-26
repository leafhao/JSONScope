# JSONScope

本地 Mac JSON 阅读与编辑工具。支持在原树展开多层 JSON 字符串，按字段预览图片、HTML、Markdown 和数学公式。

## 下载安装

[下载最新版 JSONScope 通用 DMG](https://github.com/leafhao/JSONScope/releases/latest) · macOS 13 及以上 · Apple Silicon 和 Intel Mac 共用一个安装包。

1. 在发布页的 Assets 中下载文件名以 `-universal.dmg` 结尾的文件。
2. 打开 DMG，将 **JSONScope** 拖入 **Applications（应用程序）**。更新前先保存文档并退出旧版。
3. 推出磁盘映像，从「应用程序」启动。无需安装 Node.js、Xcode、命令行工具或证书。

当前 DMG 内的 App 使用 ad-hoc 签名，未经 Apple 公证。首次打开若提示无法验证开发者，请先核对下载来源和发布页提供的 SHA-256。确认可信后，可按 [Apple 官方说明](https://support.apple.com/zh-cn/102445) 在「系统设置 → 隐私与安全性」中仅允许打开此 App。若系统明确提示有恶意软件或文件损坏，请停止安装。

## 从源码构建（可选）

如需自行编译，只需 Apple 命令行工具。默认构建当前命令行环境对应的架构。

首次使用 Git 或 Swift 的 Mac，请先在终端运行 `xcode-select --install` 并等待安装完成。已安装命令行工具可跳过。

```sh
git clone https://github.com/leafhao/JSONScope.git
cd JSONScope
./build.sh && open -R build/JSONScope.app
```

在 Finder 中把选中的 JSONScope 拖到「应用程序」，然后从那里打开。更新已有安装时，先保存文档并退出旧版，在原仓库目录运行 `git pull --ff-only`，再运行上面最后一行并替换旧版。

- 构建直接使用仓库内的预览脚本、字体和许可证，无需下载 npm 包。脚本使用 macOS 自带的 `codesign` 完成本机临时签名并校验。
- `./build.sh --universal` 同时编译 arm64 和 x86_64。运行 `./package-dmg.sh` 会重新构建通用版、运行本机自测并在 `build/` 下生成 DMG 和对应的 `.sha256` 文件。若命令行工具缺少 Intel 兼容库，打包时可使用完整 Xcode，运行 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./package-dmg.sh`。

## 使用

- 拖入 JSON 文件，或按 `⌘O` 打开。多个文档使用原生标签页。
- 支持 `.jsonl` / `.ndjson`：一行一个 JSON 值，按记录数组浏览；粘贴多条 JSON 也会自动识别。允许空行，错误会指出原文件行号。展开记录后可逐条编辑，保存保持 JSONL 格式；未修改时保留原文件字节，编辑后的记录统一为紧凑逐行输出。根节点「原始值」展示 JSONL 原文；根节点整体编辑暂不开放。
- 按 `⌘V` 从剪贴板打开新的 JSON 文档；搜索框、编辑框内仍为普通粘贴。不监听或记录剪贴板。
- 空白窗口和顶部都有「粘贴 JSON」按钮；「文件 → 输入 JSON…」（`⌘⇧N`）也支持手动输入、粘贴后修正与校验。
- 普通对象、对象数组、JSON 字符串默认展开到可扫读的值；大容器保留每 500 项分组并随滚动渐进展开。
- 左侧单行显示 key: value 与类型，收起容器后仍有内容摘要；不必逐个打开 debugInfos 的元素才能看到值。
- 点击面包屑返回祖先，`⌘[` / `⌘]` 在节点浏览记录间后退、前进；空格或 `⌘Y` 临时放大预览。
- 选中字段，右侧自动识别内容；也可手动指定图片、HTML、Markdown 或文本。
- HTML 中没有可加载图片地址的 `<img data-latex="…">` 会按内联公式渲染，带可用 `src` 的标签显示原图。无效公式会显示原文。
- 普通 URL 显示为链接，不会一律按图片处理；明确的图片后缀仍直接预览。链接上的「加载内容」按服务器响应与实际内容识别 JSON、文本、HTML、Markdown 或图片；无后缀图片也可这样识别。
- 链接返回的 JSON（包括 `.txt` 中的 JSON）会格式化展示，点击「作为 JSON 打开」可在新标签页展开、编辑和另存为本地文件。加载与编辑不会改写原字段中的 URL，也不会向服务器上传内容。
- 「原始值」保留 JSON 转义与引号。「内容」显示字符串解码或渲染后的内容。
- 双击右侧「原始值」正文直接原位编辑，保留点中的光标位置。`⌘E` 是同一编辑入口，不再弹出节点编辑窗口。
- `⌘F` 搜索字段或值，结果保留祖先链，并高亮匹配文字；支持整个文档 / 当前分支。清空搜索恢复原展开、选中与滚动位置。
- 右键复制字段名、值、原始 JSON、解析后的 JSON，或导出节点；可一键展开当前分支。
- 「复制路径」按钮直接显示当前格式；通过旁边的下拉菜单选择并记住 JSONPath、JSON Pointer、含字符串解析层的完整路径、JavaScript / Python 取值表达式。按钮、右键「复制路径」和 `⌘⌥C` 均按当前格式直接复制。后两者以 `data` 为根变量，Python 需 `import json`。跨字符串的 JSONPath / Pointer 明确限定为当前字符串内；JS / Python 表达式会自动加入所有 `JSON.parse` / `json.loads`。
- 原位编辑默认「原始 JSON」，可显式切换「文本值」或「解析后的 JSON」。从原始值进入时，引号和转义保持可见；文本模式自动处理引号并保持 String。
- `⌘↩` 应用当前草稿。切换节点时合法草稿应用到内存；非法草稿留在原节点，其他字段可继续浏览，工具栏可定位待修正草稿。
- `⌘S` 统一校验当前文档的所有草稿后保存；任一无效时不进行部分写入。上级 / 下级的重叠编辑需先应用或取消现有草稿。
- 图片预览提供缩放、适合窗口、重试和原图入口；手动内容格式按节点记住。
- 自动识别 PNG、JPEG 等常见裸 Base64 图片和 `data:image/...;base64,...`，按实际图片数据校验后在本地显示，保留原字符串。内嵌图片不产生网络请求。
- 「显示」菜单可隐藏结构树、切换紧凑 / 舒适行距。左右比例与常用路径格式会记住；业务内容和查看历史不会自动持久化。
- `⌘Z` 撤销、`⌘⇧Z` 重做。`⌘S` 保存、`⌘⇧S` 另存为、`⌘⌥S` 导出选中节点。粘贴的文档首次保存会选择路径。
- 图片可点击切换适应窗口 / 原始尺寸；「原图」使用系统默认浏览器。

## 数据与资源使用

- 查看和展开不修改数据；编辑经 JSON 校验后应用到内存，只有保存才写入文件。嵌套字符串内的修改自动逐层转义写回，保持 String 类型。
- 关闭 / 退出会提示未保存的修改。保存使用原子写入；若检测到磁盘文件被外部修改，会阻止覆盖并提示另存为。导出使用选中节点的当前原始字节。
- 编辑以字节片段替换，不经过 Double；未修改部分的重复键、数字拼写和空白保持原样。撤销可精确恢复原字节。修改过的字符串外层转义写法可能归一化，但文本含义保留。
- 本地解析，无账户、遥测、查看历史或后台剪贴板采集。
- 预览图片、HTML / Markdown 中的图片，以及主动点击链接的「加载内容」时，会请求对应资源服务器。链接加载不共享浏览器登录、Cookie 或磁盘缓存；切换字段会取消尚未完成的请求。
- HTML 经 DOMPurify 清理，禁用文档脚本、嵌入框架、表单和导航；渲染组件和字体均随 App 打包。
- 使用平坦 C 索引定位源数据，不将所有值转换为 Swift 对象；树节点按需创建，大容器每 500 项分组。
- 保留重复键、64 位以上整数和数值原始拼写，避免通过 Double 转换长 ID。
- 正常关闭文档会释放文档数据。未使用持久缓存。

## 当前版本边界

- 面向 100 MB 以内的 JSON / JSONL 文档，未实现多文件结构对比。JSONL 在内存中建立记录数组用于浏览；编辑后的保存仍为逐行 JSON，导出根节点可获得标准 JSON 数组。
- 编辑器加载选中节点的完整内容，大节点编辑会额外占用内存。撤销保留最近 50 次，历史片段总量控制在约 64 MB（最后一次操作可超过此值）。
- 较长的文本先显示开头，点击「展开剩余预览」可继续阅读，预览上限为 1.5 MB。复制、导出和编辑仍使用完整值。
- 搜索每个超长单值的前 8 MB，最多展示 200 个结果；界面有明确提示。
- 字符串内最多连续解码 8 层引号，跨字符串嵌套最多 16 层；标准 JSON 结构深度上限 512。
- 链接内容加载上限为 100 MB；文本预览保留 1.5 MB 上限，JSON 可单独打开后查看完整结构。普通网页、TXT 和接口 URL 不再自动当作图片；对没有图片后缀的链接，点击「加载内容」后按响应类型或图片签名识别。
- 链接的 403、404、过期签名、认证与网络限制不会被绕过。验证样本中的裁图返回 403，原图可访问。
- 裸 TeX 按教育数据常见写法进行尽力渲染；含歧义或非法公式时保留原文。支持 `$…$`、`$$…$$`、`\(…\)`、`\[…\]`。
- 图片上限 100 MB；Base64 文本在解码前限制为 140 MB。

## 外观与原型

内容区沿用设计原型的明暗色板：浅色模式下字符串为 `#24764e`、数字与强调色为 `#255ed5`，选中背景为 `#eaf1ff`；暗色模式有对应色值。树、编辑器和富文本预览共用颜色规则。

标题栏、标签页、弹出菜单和文件对话框使用 AppKit 原生控件，因此其形状、材质和系统强调色会随 macOS 设置变化；交互原型的网页控件只表达布局与行为。设计资料见 [Design/README.md](Design/README.md)。

## 开发与验证（安装时可跳过）

构建后可直接运行原生自测。默认使用合成数据，追加 `--benchmark` 可运行约 100 MB 的基准测试，也可传入本地样例。

```sh
build/JSONScope.app/Contents/MacOS/JSONScope --self-test
build/JSONScope.app/Contents/MacOS/JSONScope --self-test --benchmark
build/JSONScope.app/Contents/MacOS/JSONScope --self-test /path/to/request.json /path/to/response.json
```

仅维护预览组件或运行 JavaScript 测试时才需要 Node.js 22.12+ 和 npm。在仓库根目录运行以下命令。

```sh
npm ci --ignore-scripts --registry=https://registry.npmjs.org
npm test
npm run test:design
npm audit --registry=https://registry.npmjs.org
```

更新依赖时同步更新 `package-lock.json`、`Resources/Preview/` 中随 App 分发的文件及 `Resources/Licenses/` 中对应的许可证。`npm test` 会对照已安装的依赖检查预览组件。只更新 npm 版本不会改变 App 中的脚本。

## 仓库内容

- `Sources/`：Swift / AppKit 界面、JSON 索引、编辑与内置核心测试。
- `Resources/`：图标、离线预览组件、字体及第三方许可证。
- `Tests/`：富文本渲染与内容清理检查。
- `Design/`：交互设计文档、合成数据原型与原型测试，详见 [设计说明](Design/README.md)。
- `build.sh` / `make-icon.swift`：构建与图标生成工具。

`Recovery/`、`build/`、测试截图、自动化日志、`node_modules/` 和本机环境配置均由 `.gitignore` 排除。仓库不包含真实 request / response 数据或用户编辑副本。

主要源码：`Sources/JSONIndex.c` 为 JSON 字节索引，`Sources/Model.swift` 为按需树模型，`Sources/Editing.swift` 为字节编辑、路径及保存逻辑，`Sources/App.swift` 为菜单和文档入口，`Sources/Viewer.swift` / `Sources/Interface.swift` / `Sources/NativeViews.swift` 为原生界面，`Sources/TreeNavigation.swift` / `Sources/Presentation.swift` 为展开、导航及搜索，`Sources/Drafts.swift` / `Sources/DocumentActions.swift` 为草稿事务与文档操作，`Resources/Preview` 为隔离的富文本预览。

`Sources/RemoteResource.swift` / `Sources/ResourcePreview.swift` 负责链接加载、实际内容识别与只读预览；`Sources/ResourceTests.swift` 使用本地模拟响应验证类型识别、HTTP 错误与大小限制，无需联网。

第三方许可位于 `Resources/Licenses`。自写部分采用 MIT 许可。
