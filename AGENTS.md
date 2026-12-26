# JSONScope

- macOS 13 及以上的 Apple Silicon 和 Intel Mac 可直接安装 GitHub Releases 中的通用 DMG。尊重系统安全提示，勿自动绕过 Gatekeeper。
- 从源码安装时，使用 Apple 命令行工具和 `./build.sh`。在目标 Mac 本地构建，产物为 `build/JSONScope.app`，脚本会自动完成 ad-hoc 签名和验证。无需下载 npm 依赖、安装证书或修改系统安全设置。
- 用 `build/JSONScope.app/Contents/MacOS/JSONScope --self-test` 验证构建。更新应用前保留未保存的文档，避免在「应用程序」中留下多个副本。
- Node.js 和 npm 仅用于预览依赖维护和 JavaScript 测试，详见 README 的开发与验证部分。
